/**
 * ChatClientP.nc
 * Chat Client Implementation
 */

#include "../../includes/socket.h"
#include "../../includes/chat.h"
#include "../../includes/packet.h"

module ChatClientP{
    provides interface ChatClient;
    uses interface Transport;
    uses interface Timer<TMilli> as ReadTimer;
}

implementation{
    socket_t clientSocket = NULL_SOCKET;
    uint8_t myUsername[CHAT_MAX_USERNAME];
    uint8_t myUsernameLen = 0;
    uint8_t receiveBuffer[CHAT_MAX_MESSAGE];
    bool isConnected = FALSE;
    
    // Message buffering for partial TCP reads
    uint8_t messageBuffer[CHAT_MAX_MESSAGE * 2];
    uint16_t bufferLen = 0;
    
    void parseAndProcessMessage(uint8_t* data, uint16_t len);
    
    command error_t ChatClient.connect(uint8_t* username, uint8_t usernameLen, uint8_t clientPort){
        socket_addr_t serverAddr;
        uint8_t helloMsg[CHAT_MAX_USERNAME + 10];
        uint8_t msgLen;
        uint16_t written;
        error_t result;
        
        if(isConnected){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Already connected\n");
            return FAIL;
        }
        
        // Store username
        myUsernameLen = usernameLen;
        if(myUsernameLen > CHAT_MAX_USERNAME){
            myUsernameLen = CHAT_MAX_USERNAME;
        }
        memcpy(myUsername, username, myUsernameLen);
        
        // Create socket
        clientSocket = call Transport.socket();
        if(clientSocket == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Failed to create socket\n");
            return FAIL;
        }
        
        // Bind to client port
        serverAddr.port = clientPort;
        serverAddr.addr = TOS_NODE_ID;
        result = call Transport.bind(clientSocket, &serverAddr);
        if(result != SUCCESS){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Failed to bind socket\n");
            call Transport.release(clientSocket);
            clientSocket = NULL_SOCKET;
            return FAIL;
        }
        
        // Connect to server (node 1, port 41)
        serverAddr.port = CHAT_SERVER_PORT;
        serverAddr.addr = 1;
        result = call Transport.connect(clientSocket, &serverAddr);
        if(result != SUCCESS){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Failed to connect to server\n");
            call Transport.release(clientSocket);
            clientSocket = NULL_SOCKET;
            return FAIL;
        }
        
        dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Connecting to server at node 1, port %d\n", CHAT_SERVER_PORT);
        
        // Wait a bit for connection to establish, then send hello message
        // Build hello message: "hello [username]\r\n"
        msgLen = 0;
        memcpy(&helloMsg[msgLen], "hello ", 6);
        msgLen += 6;
        memcpy(&helloMsg[msgLen], username, usernameLen);
        msgLen += usernameLen;
        helloMsg[msgLen++] = '\r';
        helloMsg[msgLen++] = '\n';
        
        // Give connection time to establish
        call ReadTimer.startOneShot(2000);
        
        return SUCCESS;
    }
    
    command error_t ChatClient.sendMessage(uint8_t* message, uint8_t messageLen){
        uint8_t msgBuffer[CHAT_MAX_MESSAGE];
        uint8_t msgLen = 0;
        uint16_t written;
        
        if(!isConnected || clientSocket == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Not connected to server\n");
            return FAIL;
        }
        
        // Build message: "msg [message]\r\n"
        memcpy(&msgBuffer[msgLen], "msg ", 4);
        msgLen += 4;
        
        if(messageLen > CHAT_MAX_MESSAGE - 10){
            messageLen = CHAT_MAX_MESSAGE - 10;
        }
        
        memcpy(&msgBuffer[msgLen], message, messageLen);
        msgLen += messageLen;
        msgBuffer[msgLen++] = '\r';
        msgBuffer[msgLen++] = '\n';
        
        written = call Transport.write(clientSocket, msgBuffer, msgLen);
        
        dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Sent broadcast message (%d bytes)\n", written);
        
        return SUCCESS;
    }
    
    command error_t ChatClient.whisper(uint8_t* username, uint8_t usernameLen, uint8_t* message, uint8_t messageLen){
        uint8_t msgBuffer[CHAT_MAX_MESSAGE];
        uint8_t msgLen = 0;
        uint16_t written;
        
        if(!isConnected || clientSocket == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Not connected to server\n");
            return FAIL;
        }
        
        // Build message: "whisper [username] [message]\r\n"
        memcpy(&msgBuffer[msgLen], "whisper ", 8);
        msgLen += 8;
        
        if(usernameLen > CHAT_MAX_USERNAME){
            usernameLen = CHAT_MAX_USERNAME;
        }
        memcpy(&msgBuffer[msgLen], username, usernameLen);
        msgLen += usernameLen;
        msgBuffer[msgLen++] = ' ';
        
        if(messageLen > CHAT_MAX_MESSAGE - 20){
            messageLen = CHAT_MAX_MESSAGE - 20;
        }
        memcpy(&msgBuffer[msgLen], message, messageLen);
        msgLen += messageLen;
        msgBuffer[msgLen++] = '\r';
        msgBuffer[msgLen++] = '\n';
        
        written = call Transport.write(clientSocket, msgBuffer, msgLen);
        
        username[usernameLen] = '\0';
        dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Sent whisper to %s (%d bytes)\n", username, written);
        
        return SUCCESS;
    }
    
    command error_t ChatClient.listUsers(){
        uint8_t msgBuffer[20];
        uint8_t msgLen = 0;
        uint16_t written;
        
        if(!isConnected || clientSocket == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Not connected to server\n");
            return FAIL;
        }
        
        // Build message: "listusr\r\n"
        memcpy(&msgBuffer[msgLen], "listusr\r\n", 9);
        msgLen = 9;
        
        written = call Transport.write(clientSocket, msgBuffer, msgLen);
        
        dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Requested user list\n");
        
        return SUCCESS;
    }
    
    command error_t ChatClient.disconnect(){
        if(clientSocket != NULL_SOCKET){
            call Transport.close(clientSocket);
            call Transport.release(clientSocket);
            clientSocket = NULL_SOCKET;
        }
        isConnected = FALSE;
        call ReadTimer.stop();
        return SUCCESS;
    }
    
    event void ReadTimer.fired(){
        uint16_t bytesRead;
        uint8_t tempBuffer[CHAT_MAX_MESSAGE];
        
        if(clientSocket == NULL_SOCKET){
            return;
        }
        
        // If not yet connected, send hello message
        if(!isConnected){
            uint8_t helloMsg[CHAT_MAX_USERNAME + 10];
            uint8_t msgLen = 0;
            uint16_t written;
            
            // Build hello message: "hello [username]\r\n"
            memcpy(&helloMsg[msgLen], "hello ", 6);
            msgLen += 6;
            memcpy(&helloMsg[msgLen], myUsername, myUsernameLen);
            msgLen += myUsernameLen;
            helloMsg[msgLen++] = '\r';
            helloMsg[msgLen++] = '\n';
            
            written = call Transport.write(clientSocket, helloMsg, msgLen);
            
            if(written > 0){
                isConnected = TRUE;
                signal ChatClient.connected();
                dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Connected as %s\n", myUsername);
            }
            
            // Start periodic reading
            call ReadTimer.startPeriodic(1000);
            return;
        }
        
        // Read any incoming data
        bytesRead = call Transport.read(clientSocket, tempBuffer, CHAT_MAX_MESSAGE);
        
        if(bytesRead > 0){
            uint16_t i, msgStart = 0;
            
            // Add new data to buffer
            if(bufferLen + bytesRead < CHAT_MAX_MESSAGE * 2){
                memcpy(&messageBuffer[bufferLen], tempBuffer, bytesRead);
                bufferLen += bytesRead;
            }
            
            // Process all complete messages (terminated with \r\n)
            for(i = 0; i < bufferLen - 1; i++){
                if(messageBuffer[i] == '\r' && messageBuffer[i+1] == '\n'){
                    // Found complete message
                    if(i - msgStart > 0){
                        parseAndProcessMessage(&messageBuffer[msgStart], i - msgStart + 2);
                    }
                    msgStart = i + 2;
                }
            }
            
            // Move remaining incomplete data to start of buffer
            if(msgStart > 0){
                uint16_t remaining = bufferLen - msgStart;
                if(remaining > 0){
                    memmove(messageBuffer, &messageBuffer[msgStart], remaining);
                }
                bufferLen = remaining;
            }
        }
    }
    
    void parseAndProcessMessage(uint8_t* data, uint16_t len){
        uint16_t i, j;
        uint8_t sender[CHAT_MAX_USERNAME];
        uint8_t senderLen = 0;
        uint8_t message[CHAT_MAX_MESSAGE];
        uint8_t messageLen = 0;
        
        // Look for message patterns
        // Broadcast format: "[sender]: [message]\r\n"
        // Whisper format: "[sender] whispers: [message]\r\n"
        // User list format: "listUsrRply [user1], [user2], ...\r\n"
        
        // Check for user list reply
        if(len > 11 && data[0] == 'l' && data[1] == 'i' && data[2] == 's' && data[3] == 't'){
            // Parse "listUsrRply "
            for(i = 12; i < len && data[i] != '\r'; i++){
                message[messageLen++] = data[i];
            }
            message[messageLen] = '\0';  // Null-terminate for printing
            signal ChatClient.userListReceived(message, messageLen);
            dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Received user list: %s\n", message);
            return;
        }
        
        // Check for whisper
        for(i = 0; i < len - 9; i++){
            if(data[i] == ' ' && data[i+1] == 'w' && data[i+2] == 'h' && 
               data[i+3] == 'i' && data[i+4] == 's' && data[i+5] == 'p' &&
               data[i+6] == 'e' && data[i+7] == 'r' && data[i+8] == 's' && data[i+9] == ':'){
                // Extract sender (before " whispers:")
                for(j = 0; j < i; j++){
                    sender[senderLen++] = data[j];
                }
                // Extract message (after ": ")
                i += 11;  // Skip " whispers: "
                for(; i < len && data[i] != '\r'; i++){
                    message[messageLen++] = data[i];
                }
                sender[senderLen] = '\0';  // Null-terminate for printing
                message[messageLen] = '\0';  // Null-terminate for printing
                signal ChatClient.whisperReceived(sender, senderLen, message, messageLen);
                dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Whisper from %s: %s\n", sender, message);
                return;
            }
        }
        
        // Check for broadcast message (format: "[sender]: [message]\r\n")
        for(i = 0; i < len - 1; i++){
            if(data[i] == ':' && data[i+1] == ' '){
                // Extract sender (before ": ")
                for(j = 0; j < i; j++){
                    sender[senderLen++] = data[j];
                }
                // Extract message (after ": ")
                i += 2;
                for(; i < len && data[i] != '\r'; i++){
                    message[messageLen++] = data[i];
                }
                sender[senderLen] = '\0';  // Null-terminate for printing
                message[messageLen] = '\0';  // Null-terminate for printing
                signal ChatClient.messageReceived(sender, senderLen, message, messageLen);
                dbg(TRANSPORT_CHANNEL, "[CHAT CLIENT] Message from %s: %s\n", sender, message);
                return;
            }
        }
    }
    
    // Default event implementations
    default event void ChatClient.messageReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen){}
    default event void ChatClient.whisperReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen){}
    default event void ChatClient.userListReceived(uint8_t* userList, uint8_t listLen){}
    default event void ChatClient.connected(){}
    default event void ChatClient.disconnected(){}
}
