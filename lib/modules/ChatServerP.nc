/**
 * ChatServerP.nc
 * Chat Server Implementation
 */

#include "../../includes/socket.h"
#include "../../includes/chat.h"
#include "../../includes/packet.h"

module ChatServerP{
    provides interface ChatServer;
    uses interface Transport;
    uses interface Timer<TMilli> as AcceptTimer;
    uses interface Timer<TMilli> as ReadTimer;
}

implementation{
    socket_t listenSocket = NULL_SOCKET;
    chat_client_t clients[CHAT_MAX_CLIENTS];
    uint8_t numClients = 0;
    bool serverRunning = FALSE;
    
    void parseClientMessage(uint8_t clientIdx, uint8_t* data, uint16_t len);
    void broadcastMessage(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen);
    void sendWhisper(uint8_t* sender, uint8_t senderLen, uint8_t* recipient, uint8_t recipientLen, uint8_t* message, uint8_t messageLen);
    void sendUserList(uint8_t clientIdx);
    int8_t findClientByUsername(uint8_t* username, uint8_t usernameLen);
    
    command error_t ChatServer.start(uint8_t port){
        socket_addr_t addr;
        uint8_t i;
        error_t result;
        
        if(serverRunning){
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Server already running\n");
            return FAIL;
        }
        
        // Initialize client array
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            clients[i].active = FALSE;
            clients[i].fd = NULL_SOCKET;
            clients[i].usernameLen = 0;
        }
        numClients = 0;
        
        // Create listening socket
        listenSocket = call Transport.socket();
        if(listenSocket == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Failed to create listening socket\n");
            return FAIL;
        }
        
        // Bind to port
        addr.port = port;
        addr.addr = TOS_NODE_ID;
        result = call Transport.bind(listenSocket, &addr);
        if(result != SUCCESS){
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Failed to bind to port %d\n", port);
            call Transport.release(listenSocket);
            listenSocket = NULL_SOCKET;
            return FAIL;
        }
        
        // Start listening
        result = call Transport.listen(listenSocket);
        if(result != SUCCESS){
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Failed to listen\n");
            call Transport.release(listenSocket);
            listenSocket = NULL_SOCKET;
            return FAIL;
        }
        
        serverRunning = TRUE;
        
        // Start timers
        call AcceptTimer.startPeriodic(500);  // Check for new connections
        call ReadTimer.startPeriodic(1000);   // Read from clients
        
        dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Server started on port %d\n", port);
        
        return SUCCESS;
    }
    
    command error_t ChatServer.stop(){
        uint8_t i;
        
        if(!serverRunning){
            return FAIL;
        }
        
        // Close all client connections
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            if(clients[i].active && clients[i].fd != NULL_SOCKET){
                call Transport.close(clients[i].fd);
                call Transport.release(clients[i].fd);
                clients[i].active = FALSE;
                clients[i].fd = NULL_SOCKET;
            }
        }
        
        // Close listening socket
        if(listenSocket != NULL_SOCKET){
            call Transport.close(listenSocket);
            call Transport.release(listenSocket);
            listenSocket = NULL_SOCKET;
        }
        
        call AcceptTimer.stop();
        call ReadTimer.stop();
        
        serverRunning = FALSE;
        numClients = 0;
        
        dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Server stopped\n");
        
        return SUCCESS;
    }
    
    event void AcceptTimer.fired(){
        socket_t newSocket;
        uint8_t i;
        
        if(!serverRunning || listenSocket == NULL_SOCKET){
            return;
        }
        
        // Try to accept new connections
        newSocket = call Transport.accept(listenSocket);
        
        if(newSocket != NULL_SOCKET){
            // Find free slot for new client
            for(i = 0; i < CHAT_MAX_CLIENTS; i++){
                if(!clients[i].active){
                    clients[i].fd = newSocket;
                    clients[i].active = TRUE;
                    clients[i].usernameLen = 0;
                    clients[i].bufferLen = 0;
                    numClients++;
                    
                    dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] New client connected (slot %d, fd %d)\n", i, newSocket);
                    break;
                }
            }
            
            if(i == CHAT_MAX_CLIENTS){
                // No free slots, close connection
                call Transport.close(newSocket);
                call Transport.release(newSocket);
                dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Server full, rejected connection\n");
            }
        }
    }
    
    event void ReadTimer.fired(){
        uint8_t i;
        uint16_t bytesRead;
        uint8_t buffer[CHAT_MAX_MESSAGE];
        
        if(!serverRunning){
            return;
        }
        
        // Read from all active clients
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            if(clients[i].active && clients[i].fd != NULL_SOCKET){
                bytesRead = call Transport.read(clients[i].fd, buffer, CHAT_MAX_MESSAGE);
                
                if(bytesRead > 0){
                    uint16_t j, msgStart = 0;
                    
                    // Add new data to this client's buffer
                    if(clients[i].bufferLen + bytesRead < CHAT_MAX_MESSAGE * 2){
                        memcpy(&clients[i].messageBuffer[clients[i].bufferLen], buffer, bytesRead);
                        clients[i].bufferLen += bytesRead;
                    }
                    
                    // Process all complete messages (terminated with \r\n)
                    for(j = 0; j < clients[i].bufferLen - 1; j++){
                        if(clients[i].messageBuffer[j] == '\r' && clients[i].messageBuffer[j+1] == '\n'){
                            // Found complete message
                            if(j - msgStart > 0){
                                parseClientMessage(i, &clients[i].messageBuffer[msgStart], j - msgStart + 2);
                            }
                            msgStart = j + 2;
                        }
                    }
                    
                    // Move remaining incomplete data to start of buffer
                    if(msgStart > 0){
                        uint16_t remaining = clients[i].bufferLen - msgStart;
                        if(remaining > 0){
                            memmove(clients[i].messageBuffer, &clients[i].messageBuffer[msgStart], remaining);
                        }
                        clients[i].bufferLen = remaining;
                    }
                }
            }
        }
    }
    
    void parseClientMessage(uint8_t clientIdx, uint8_t* data, uint16_t len){
        uint16_t i, j;
        uint8_t username[CHAT_MAX_USERNAME];
        uint8_t usernameLen = 0;
        uint8_t message[CHAT_MAX_MESSAGE];
        uint8_t messageLen = 0;
        
        // Check for hello message: "hello [username]\r\n"
        if(len > 6 && data[0] == 'h' && data[1] == 'e' && data[2] == 'l' && 
           data[3] == 'l' && data[4] == 'o' && data[5] == ' '){
            // Extract username
            for(i = 6; i < len && data[i] != '\r' && data[i] != '\n'; i++){
                if(usernameLen < CHAT_MAX_USERNAME){
                    username[usernameLen++] = data[i];
                }
            }
            
            // Store username for this client
            clients[clientIdx].usernameLen = usernameLen;
            memcpy(clients[clientIdx].username, username, usernameLen);
            clients[clientIdx].username[usernameLen] = '\0';
            username[usernameLen] = '\0';  // Null-terminate for printing
            
            signal ChatServer.clientConnected(username, usernameLen, clients[clientIdx].nodeAddr);
            
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Client %d identified as: %s\n", clientIdx, username);
            return;
        }
        
        // Check for broadcast message: "msg [message]\r\n"
        if(len > 4 && data[0] == 'm' && data[1] == 's' && data[2] == 'g' && data[3] == ' '){
            // Extract message
            for(i = 4; i < len && data[i] != '\r' && data[i] != '\n'; i++){
                if(messageLen < CHAT_MAX_MESSAGE){
                    message[messageLen++] = data[i];
                }
            }
            
            // Broadcast to all clients
            message[messageLen] = '\0';  // Null-terminate for printing
            broadcastMessage(clients[clientIdx].username, clients[clientIdx].usernameLen, message, messageLen);
            
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Broadcast from %s: %s\n", 
                clients[clientIdx].username, message);
            return;
        }
        
        // Check for whisper: "whisper [username] [message]\r\n"
        if(len > 8 && data[0] == 'w' && data[1] == 'h' && data[2] == 'i' && 
           data[3] == 's' && data[4] == 'p' && data[5] == 'e' && data[6] == 'r' && data[7] == ' '){
            // Extract recipient username
            for(i = 8; i < len && data[i] != ' '; i++){
                if(usernameLen < CHAT_MAX_USERNAME){
                    username[usernameLen++] = data[i];
                }
            }
            
            // Skip space
            i++;
            
            // Extract message
            for(; i < len && data[i] != '\r' && data[i] != '\n'; i++){
                if(messageLen < CHAT_MAX_MESSAGE){
                    message[messageLen++] = data[i];
                }
            }
            
            // Send whisper
            username[usernameLen] = '\0';  // Null-terminate for printing
            message[messageLen] = '\0';  // Null-terminate for printing
            sendWhisper(clients[clientIdx].username, clients[clientIdx].usernameLen, 
                       username, usernameLen, message, messageLen);
            
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Whisper from %s to %s: %s\n", 
                clients[clientIdx].username, username, message);
            return;
        }
        
        // Check for list users: "listusr\r\n"
        if(len >= 7 && data[0] == 'l' && data[1] == 'i' && data[2] == 's' && 
           data[3] == 't' && data[4] == 'u' && data[5] == 's' && data[6] == 'r'){
            sendUserList(clientIdx);
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] User list requested by %s\n", 
                clients[clientIdx].username);
            return;
        }
    }
    
    void broadcastMessage(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen){
        uint8_t i;
        uint8_t msgBuffer[CHAT_MAX_MESSAGE];
        uint8_t msgLen = 0;
        uint16_t written;
        
        // Build message: "[sender]: [message]\r\n"
        memcpy(&msgBuffer[msgLen], sender, senderLen);
        msgLen += senderLen;
        msgBuffer[msgLen++] = ':';
        msgBuffer[msgLen++] = ' ';
        memcpy(&msgBuffer[msgLen], message, messageLen);
        msgLen += messageLen;
        msgBuffer[msgLen++] = '\r';
        msgBuffer[msgLen++] = '\n';
        
        // Send to all clients
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            if(clients[i].active && clients[i].fd != NULL_SOCKET && clients[i].usernameLen > 0){
                written = call Transport.write(clients[i].fd, msgBuffer, msgLen);
            }
        }
    }
    
    void sendWhisper(uint8_t* sender, uint8_t senderLen, uint8_t* recipient, uint8_t recipientLen, uint8_t* message, uint8_t messageLen){
        int8_t recipientIdx;
        uint8_t msgBuffer[CHAT_MAX_MESSAGE];
        uint8_t msgLen = 0;
        uint16_t written;
        
        // Find recipient
        recipientIdx = findClientByUsername(recipient, recipientLen);
        
        if(recipientIdx < 0){
            dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Recipient not found: %s\n", recipient);
            return;
        }
        
        // Build message: "[sender] whispers: [message]\r\n"
        memcpy(&msgBuffer[msgLen], sender, senderLen);
        msgLen += senderLen;
        memcpy(&msgBuffer[msgLen], " whispers: ", 11);
        msgLen += 11;
        memcpy(&msgBuffer[msgLen], message, messageLen);
        msgLen += messageLen;
        msgBuffer[msgLen++] = '\r';
        msgBuffer[msgLen++] = '\n';
        
        // Send to recipient
        written = call Transport.write(clients[recipientIdx].fd, msgBuffer, msgLen);
    }
    
    void sendUserList(uint8_t clientIdx){
        uint8_t msgBuffer[CHAT_MAX_MESSAGE];
        uint8_t msgLen = 0;
        uint8_t i;
        bool first = TRUE;
        uint16_t written;
        
        // Build message: "listUsrRply [user1], [user2], ...\r\n"
        memcpy(&msgBuffer[msgLen], "listUsrRply ", 12);
        msgLen = 12;
        
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            if(clients[i].active && clients[i].usernameLen > 0){
                if(!first){
                    msgBuffer[msgLen++] = ',';
                    msgBuffer[msgLen++] = ' ';
                }
                memcpy(&msgBuffer[msgLen], clients[i].username, clients[i].usernameLen);
                msgLen += clients[i].usernameLen;
                first = FALSE;
            }
        }
        
        msgBuffer[msgLen++] = '\r';
        msgBuffer[msgLen++] = '\n';
        
        // Send to requesting client
        written = call Transport.write(clients[clientIdx].fd, msgBuffer, msgLen);
    }
    
    int8_t findClientByUsername(uint8_t* username, uint8_t usernameLen){
        uint8_t i, j;
        bool match;
        
        for(i = 0; i < CHAT_MAX_CLIENTS; i++){
            if(clients[i].active && clients[i].usernameLen == usernameLen){
                match = TRUE;
                for(j = 0; j < usernameLen; j++){
                    if(clients[i].username[j] != username[j]){
                        match = FALSE;
                        break;
                    }
                }
                if(match){
                    return i;
                }
            }
        }
        
        return -1;
    }
    
    // Default event implementations
    default event void ChatServer.clientConnected(uint8_t* username, uint8_t usernameLen, uint16_t nodeAddr){}
    default event void ChatServer.clientDisconnected(uint8_t* username, uint8_t usernameLen){}
}
