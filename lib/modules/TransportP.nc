/**
 * TransportP.nc
 * 
 */

#include "../../includes/socket.h"
#include "../../includes/tcp.h"
#include "../../includes/packet.h"
#include "../../includes/protocol.h"
#include "../../includes/channels.h"

module TransportP{
    provides interface Transport;
    
    uses interface SimpleSend;
    uses interface Timer<TMilli> as ConnectionTimer;
    uses interface Timer<TMilli> as RetransmitTimer;
    uses interface Random;
    uses interface Boot;
}

implementation{
    // Socket storage - array of sockets
    socket_store_t sockets[MAX_NUM_OF_SOCKETS];
    bool initialized = FALSE;
    
    // Maximum sliding window size (number of unacknowledged packets allowed)
    #define MAX_WINDOW_SIZE 10
    
    // Initial congestion window (slow start)
    #define INITIAL_CWND 1
    
    // Initial slow start threshold
    #define INITIAL_SSTHRESH 8
    
    // Retransmission timeout (in timer ticks, 500ms each, so 4 ticks = 2 seconds)
    #define RETRANSMIT_TIMEOUT_TICKS 4
    
    // Handshake retransmission timeout (3 seconds = 6 ticks)
    #define HANDSHAKE_TIMEOUT_TICKS 6
    
    // Maximum handshake retries before giving up
    #define MAX_HANDSHAKE_RETRIES 10
    
    // Retransmission tracking
    uint8_t retransmitCounter[MAX_NUM_OF_SOCKETS];
    bool awaitingAck[MAX_NUM_OF_SOCKETS];
    
    // Handshake retransmission tracking
    uint8_t handshakeCounter[MAX_NUM_OF_SOCKETS];
    uint8_t handshakeRetries[MAX_NUM_OF_SOCKETS];
    bool awaitingHandshake[MAX_NUM_OF_SOCKETS];
    
    // Track last ACK for duplicate detection
    uint16_t lastAckReceived[MAX_NUM_OF_SOCKETS];
    
    // Pending connections for accept() - stores sockets in SYN_RCVD state
    socket_t pendingConnections[MAX_NUM_OF_SOCKETS];
    uint8_t numPendingConnections = 0;
    
    // Helper to find free socket
    socket_t findFreeSocket();
    
    // Helper to find socket by fd
    socket_store_t* getSocket(socket_t fd);
    
    // Helper to find socket by address (for incoming connections)
    socket_t findSocketByAddr(uint8_t srcPort, uint8_t destPort, uint16_t destAddr);
    
    // Helper to find listening socket by port
    socket_t findListeningSocket(uint8_t port);
    
    // Helper to add pending connection
    void addPendingConnection(socket_t fd);
    
    // Helper to get pending connection
    socket_t getPendingConnection();
    
    // TCP packet handlers
    void handleSYN(pack* package, tcp_packet* tcpPack);
    void handleSYNACK(pack* package, tcp_packet* tcpPack);
    void handleACK(pack* package, tcp_packet* tcpPack);
    void handleDATA(pack* package, tcp_packet* tcpPack);
    void handleFIN(pack* package, tcp_packet* tcpPack);
    void handleFINACK(pack* package, tcp_packet* tcpPack);
    
    // Send TCP packet
    error_t sendTCPPacket(socket_t fd, uint8_t flags, uint16_t seq, uint16_t ack, uint8_t* data, uint8_t dataLen);
    
    // Send data from buffer
    void sendPendingData(socket_t fd);
    
    // Initialize sockets on boot
    void initSockets(){
        int i;
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            sockets[i].flag = 0;
            sockets[i].state = CLOSED;
            sockets[i].src = 0;
            sockets[i].dest.port = 0;
            sockets[i].dest.addr = 0;
            sockets[i].lastWritten = 0;
            sockets[i].lastAck = 0;
            sockets[i].lastSent = 0;
            sockets[i].lastRead = 0;
            sockets[i].lastRcvd = 0;
            sockets[i].nextExpected = 0;
            sockets[i].RTT = 0;
            sockets[i].effectiveWindow = SOCKET_BUFFER_SIZE;
            
            // Initialize congestion control
            sockets[i].cwnd = INITIAL_CWND;
            sockets[i].ssthresh = INITIAL_SSTHRESH;
            sockets[i].dupAckCount = 0;
            
            retransmitCounter[i] = 0;
            awaitingAck[i] = FALSE;
            lastAckReceived[i] = 0;
            pendingConnections[i] = NULL_SOCKET;
            
            // Initialize handshake tracking
            handshakeCounter[i] = 0;
            handshakeRetries[i] = 0;
            awaitingHandshake[i] = FALSE;
        }
        numPendingConnections = 0;
        call RetransmitTimer.startPeriodic(500); // Check every 500ms
    }
    
    // Transport Interface Commands
    
    // Boot event to initialize sockets
    event void Boot.booted(){
        if(!initialized){
            initSockets();
            initialized = TRUE;
        }
    }
    
    /**
     * Get a socket if there is one available.
     * @return socket_t - file descriptor or NULL socket
     */
    command socket_t Transport.socket(){
        socket_t fd;
        
        if(!initialized){
            initSockets();
            initialized = TRUE;
        }
        
        fd = findFreeSocket();
        
        if(fd != NULL_SOCKET){
            sockets[fd].flag = 1;  // Mark as in use
            sockets[fd].state = CLOSED;
        }
        
        return fd;
    }
    
    /**
     * Bind a socket with an address.
     */
    command error_t Transport.bind(socket_t fd, socket_addr_t *addr){
        socket_store_t* sock = getSocket(fd);
        
        if(sock == NULL){
            dbg(TRANSPORT_CHANNEL, "Bind FAILED: invalid socket fd=%d\n", fd);
            return FAIL;
        }
        
        sock->src = addr->port;
        
        return SUCCESS;
    }
    
    /**
     * Listen to the socket and wait for a connection.
     */
    command error_t Transport.listen(socket_t fd){
        socket_store_t* sock = getSocket(fd);
        
        if(sock == NULL){
            dbg(TRANSPORT_CHANNEL, "Listen FAILED: invalid socket fd=%d\n", fd);
            return FAIL;
        }
        
        sock->state = LISTEN;
        
        return SUCCESS;
    }
    
    /**
     * Accept incoming connection.
     * Returns a new socket for an established connection, or NULL_SOCKET if none available
     */
    command socket_t Transport.accept(socket_t fd){
        socket_store_t* listenSock = getSocket(fd);
        socket_t newFd;
        socket_store_t* newSock;
        
        if(listenSock == NULL || listenSock->state != LISTEN){
            return NULL_SOCKET;
        }
        
        // Check if there's a pending connection that's fully established
        newFd = getPendingConnection();
        
        if(newFd != NULL_SOCKET){
            newSock = getSocket(newFd);
            if(newSock != NULL && newSock->state == ESTABLISHED){
                return newFd;
            }
        }
        
        return NULL_SOCKET;
    }
    
    /**
     * Attempts a connection to an address.
     */
    command error_t Transport.connect(socket_t fd, socket_addr_t *addr){
        socket_store_t* sock = getSocket(fd);
        tcp_packet tcpPack;
        
        if(sock == NULL){
            dbg(TRANSPORT_CHANNEL, "Connect FAILED: invalid socket fd=%d\n", fd);
            return FAIL;
        }
        
        // Set destination
        sock->dest.port = addr->port;
        sock->dest.addr = addr->addr;
        sock->state = SYN_SENT;
        
        // Initialize congestion control for new connection
        sock->cwnd = INITIAL_CWND;
        sock->ssthresh = INITIAL_SSTHRESH;
        sock->dupAckCount = 0;
        
        dbg(PROJECT3TGEN_CHANNEL, "Syn Packet Sent to Node %d Port %d\n", 
            addr->addr, addr->port);
        
        dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: Connection started - cwnd=%d, ssthresh=%d\n",
            fd, sock->cwnd, sock->ssthresh);
        
        // Start handshake tracking
        awaitingHandshake[fd] = TRUE;
        handshakeCounter[fd] = 0;
        handshakeRetries[fd] = 0;
        
        // Send SYN packet
        sendTCPPacket(fd, TCP_FLAG_SYN, 0, 0, NULL, 0);
        
        return SUCCESS;
    }
    
    /**
     * Write to the socket from a buffer.
     * Writes data to send buffer and attempts to send immediately
     */
    command uint16_t Transport.write(socket_t fd, uint8_t *buff, uint16_t bufflen){
        socket_store_t* sock = getSocket(fd);
        uint16_t written = 0;
        uint16_t available;
        
        if(sock == NULL || sock->state != ESTABLISHED){
            return 0;
        }
        
        // Calculate available space in send buffer
        available = SOCKET_BUFFER_SIZE - (sock->lastWritten - sock->lastAck);
        
        dbg(TRANSPORT_CHANNEL, "[BUFFER] Write: fd=%d, requested=%d, available=%d, lastWritten=%d, lastAck=%d, unacked=%d\n", 
            fd, bufflen, available, sock->lastWritten, sock->lastAck, sock->lastWritten - sock->lastAck);
        
        if(available == 0){
            dbg(TRANSPORT_CHANNEL, "[BUFFER] Write: fd=%d buffer full (send buffer exhausted)\n", fd);
            return 0;
        }
        
        // Write as much as possible
        if(bufflen > available){
            written = available;
        } else {
            written = bufflen;
        }
        
        // Copy to send buffer (circular buffer)
        memcpy(&sock->sendBuff[sock->lastWritten % SOCKET_BUFFER_SIZE], buff, written);
        sock->lastWritten += written;
        
        dbg(TRANSPORT_CHANNEL, "[BUFFER] Write: fd=%d, wrote=%d bytes, new lastWritten=%d\n", 
            fd, written, sock->lastWritten);
        
        // Try to send pending data immediately
        sendPendingData(fd);
        
        return written;
    }
    
    /**
     * Read from the socket and write to buffer.
     * Returns number of bytes read
     */
    command uint16_t Transport.read(socket_t fd, uint8_t *buff, uint16_t bufflen){
        socket_store_t* sock = getSocket(fd);
        uint16_t available;
        uint16_t toRead;
        uint16_t i;
        
        if(sock == NULL){
            return 0;
        }
        
        // Calculate available data
        available = sock->lastRcvd - sock->lastRead;
        
        if(available == 0){
            return 0;
        }
        
        // Read as much as possible
        toRead = (bufflen < available) ? bufflen : available;
        
        // Copy from receive buffer (circular buffer)
        memcpy(buff, &sock->rcvdBuff[sock->lastRead % SOCKET_BUFFER_SIZE], toRead);
        sock->lastRead += toRead;
        
        // Update window
        sock->effectiveWindow = SOCKET_BUFFER_SIZE - (sock->lastRcvd - sock->lastRead);
        
        return toRead;
    }
    
    /**
     * Close the socket.
     */
    command error_t Transport.close(socket_t fd){
        socket_store_t* sock = getSocket(fd);
        
        if(sock == NULL){
            return FAIL;
        }
        
        // Only send FIN when all written data has been acknowledged
        if(sock->state == ESTABLISHED){
            if(sock->lastAck >= sock->lastWritten){
                // All data acknowledged - safe to send FIN
                sendTCPPacket(fd, TCP_FLAG_FIN, sock->lastWritten, sock->nextExpected, NULL, 0);
                sock->state = CLOSED;
                sock->flag = 0;
            } else {
                // Data still pending - defer FIN until acknowledged
                // Mark socket for closing after all data acked
                sock->state = CLOSING;
            }
        } else {
            // Not established - just close
            sock->state = CLOSED;
            sock->flag = 0;
        }
        
        return SUCCESS;
    }
    
    /**
     * Hard close (release) socket.
     */
    command error_t Transport.release(socket_t fd){
        socket_store_t* sock = getSocket(fd);
        
        if(sock == NULL){
            return FAIL;
        }
        
        sock->state = CLOSED;
        sock->flag = 0;
        
        return SUCCESS;
    }
    
    /**
     * Receive and handle incoming TCP packet.
     */
    command error_t Transport.receive(pack* package){
        tcp_packet* tcpPack = (tcp_packet*)(package->payload);
        
        // Handle based on flags (check combinations in priority order)
        if(tcpPack->flags & TCP_FLAG_SYN){
            if(tcpPack->flags & TCP_FLAG_ACK){
                handleSYNACK(package, tcpPack);
            } else {
                handleSYN(package, tcpPack);
            }
        } else if(tcpPack->flags & TCP_FLAG_FIN){
            if(tcpPack->flags & TCP_FLAG_ACK){
                handleFINACK(package, tcpPack);
            } else {
                handleFIN(package, tcpPack);
            }
        } else if(tcpPack->flags & TCP_FLAG_DATA){
            handleDATA(package, tcpPack);
        } else if(tcpPack->flags & TCP_FLAG_ACK){
            handleACK(package, tcpPack);
        }
        
        return SUCCESS;
    }
    
    // Helper Functions
    
    socket_t findFreeSocket(){
        int i;
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(sockets[i].flag == 0){
                return (socket_t)i;
            }
        }
        return NULL_SOCKET;
    }
    
    socket_store_t* getSocket(socket_t fd){
        if(fd >= MAX_NUM_OF_SOCKETS || sockets[fd].flag == 0){
            return NULL;
        }
        return &sockets[fd];
    }
    
    socket_t findSocketByAddr(uint8_t srcPort, uint8_t destPort, uint16_t destAddr){
        int i;
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(sockets[i].flag == 1 && 
               sockets[i].src == srcPort &&
               sockets[i].dest.port == destPort &&
               sockets[i].dest.addr == destAddr){
                return (socket_t)i;
            }
        }
        return NULL_SOCKET;
    }
    
    error_t sendTCPPacket(socket_t fd, uint8_t flags, uint16_t seq, uint16_t ack, uint8_t* data, uint8_t dataLen){
        socket_store_t* sock = getSocket(fd);
        pack packet;
        tcp_packet tcpPack;
        
        if(sock == NULL){
            return FAIL;
        }
        
        // Build TCP packet
        tcpPack.srcPort = sock->src;
        tcpPack.destPort = sock->dest.port;
        tcpPack.seq = seq;
        tcpPack.ack = ack;
        tcpPack.flags = flags;
        tcpPack.advertisedWindow = sock->effectiveWindow;
        
        // Per spec: SYN, ACK, or FIN packets never carry payload data
        if(flags & (TCP_FLAG_SYN | TCP_FLAG_FIN)){
            tcpPack.len = 0;
        } else {
            tcpPack.len = dataLen;
            if(data != NULL && dataLen > 0){
                memcpy(tcpPack.payload, data, dataLen);
            }
        }
        
        // Build packet
        packet.src = TOS_NODE_ID;
        packet.dest = sock->dest.addr;
        packet.TTL = MAX_TTL;
        packet.seq = call Random.rand16();
        packet.protocol = PROTOCOL_TCP;
        memcpy(packet.payload, &tcpPack, sizeof(tcp_packet));
        
        // Send via broadcast so FloodingC can intercept and route the packet
        return call SimpleSend.send(packet, AM_BROADCAST_ADDR);
    }
    
    // TCP Packet Handlers
    
    void handleSYN(pack* package, tcp_packet* tcpPack){
        socket_t listenFd, newFd;
        socket_store_t* listenSock;
        socket_store_t* newSock;
        
        dbg(PROJECT3TGEN_CHANNEL, "Syn Packet Arrived from Node %d for Port %d\n", 
            package->src, tcpPack->destPort);
        
        // Check if this is a duplicate SYN (already have socket in SYN_RCVD for this connection)
        newFd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        if(newFd != NULL_SOCKET){
            newSock = getSocket(newFd);
            if(newSock->state == SYN_RCVD){
                // Duplicate SYN - resend SYN-ACK
                dbg(TRANSPORT_CHANNEL, "[HANDSHAKE] fd=%d: Duplicate SYN received, resending SYN-ACK\n", newFd);
                sendTCPPacket(newFd, TCP_FLAG_SYN | TCP_FLAG_ACK, 0, newSock->nextExpected, NULL, 0);
                return;
            }
        }
        
        // Find listening socket on this port
        listenFd = findListeningSocket(tcpPack->destPort);
        
        if(listenFd == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[SERVER] ERROR: No listening socket on port %d\n", tcpPack->destPort);
            return;
        }
        
        listenSock = getSocket(listenFd);
        if(listenSock->state != LISTEN){
            return;
        }
        
        // Allocate new socket for this connection
        newFd = findFreeSocket();
        if(newFd == NULL_SOCKET){
            dbg(TRANSPORT_CHANNEL, "[SERVER] ERROR: Cannot accept connection - no free sockets\n");
            return;
        }
        
        newSock = &sockets[newFd];
        newSock->flag = 1;
        newSock->state = SYN_RCVD;
        newSock->src = tcpPack->destPort;
        newSock->dest.addr = package->src;
        newSock->dest.port = tcpPack->srcPort;
        newSock->nextExpected = tcpPack->seq + 1;
        newSock->lastAck = 0;
        newSock->lastWritten = 0;
        newSock->lastSent = 0;
        newSock->lastRead = 0;
        newSock->lastRcvd = 0;
        newSock->effectiveWindow = SOCKET_BUFFER_SIZE;
        
        // Initialize congestion control for new connection
        newSock->cwnd = INITIAL_CWND;
        newSock->ssthresh = INITIAL_SSTHRESH;
        newSock->dupAckCount = 0;
        
        dbg(PROJECT3TGEN_CHANNEL, "Syn Ack Packet Sent to Node %d for Port %d\n", 
            package->src, tcpPack->destPort);
        
        // Start handshake tracking for SYN-ACK
        awaitingHandshake[newFd] = TRUE;
        handshakeCounter[newFd] = 0;
        handshakeRetries[newFd] = 0;
        
        // Send SYN-ACK
        sendTCPPacket(newFd, TCP_FLAG_SYN | TCP_FLAG_ACK, 0, newSock->nextExpected, NULL, 0);
        
        // Add to pending connections for accept()
        addPendingConnection(newFd);
    }
    
    void handleSYNACK(pack* package, tcp_packet* tcpPack){
        socket_t fd;
        socket_store_t* sock;
        
        dbg(PROJECT3TGEN_CHANNEL, "Syn Ack Packet Arrived from Node %d for Port %d\n", 
            package->src, tcpPack->destPort);
        
        // Find socket
        fd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        
        if(fd == NULL_SOCKET){
            return;
        }
        
        sock = getSocket(fd);
        
        // If already ESTABLISHED, this is a duplicate SYN-ACK (our ACK was lost)
        // Resend the ACK to help server complete handshake
        if(sock->state == ESTABLISHED){
            dbg(TRANSPORT_CHANNEL, "[HANDSHAKE] fd=%d: Duplicate SYN-ACK received, resending ACK\n", fd);
            sendTCPPacket(fd, TCP_FLAG_ACK, sock->lastWritten, sock->nextExpected, NULL, 0);
            return;
        }
        
        if(sock->state != SYN_SENT){
            return;
        }
        
        // Connection established
        sock->state = ESTABLISHED;
        sock->nextExpected = tcpPack->seq + 1;
        
        // Clear handshake tracking - handshake complete
        awaitingHandshake[fd] = FALSE;
        handshakeCounter[fd] = 0;
        handshakeRetries[fd] = 0;
        
        // Initialize sequence numbers: SYN consumed seq 0, so data starts at 1
        sock->lastWritten = 1;
        sock->lastAck = 1;
        sock->lastSent = 1;
        
        dbg(PROJECT3TGEN_CHANNEL, "Connection Established with Node %d Port %d\n", 
            package->src, tcpPack->srcPort);
        
        // Send final ACK (with seq=1 since SYN consumed seq=0)
        sendTCPPacket(fd, TCP_FLAG_ACK, 1, sock->nextExpected, NULL, 0);
    }
    
    void handleACK(pack* package, tcp_packet* tcpPack){
        socket_t fd;
        socket_store_t* sock;
        
        fd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        
        if(fd == NULL_SOCKET){
            return;
        }
        
        sock = getSocket(fd);
        
        // If in SYN_RCVD, move to ESTABLISHED (3-way handshake complete)
        if(sock->state == SYN_RCVD){
            sock->state = ESTABLISHED;
            
            // Clear handshake tracking - handshake complete
            awaitingHandshake[fd] = FALSE;
            handshakeCounter[fd] = 0;
            handshakeRetries[fd] = 0;
            
            // Initialize sequence numbers: SYN-ACK consumed seq 0, so expect data starting at 1
            sock->lastWritten = 1;
            sock->lastAck = 1;
            sock->lastSent = 1;
            
            dbg(PROJECT3TGEN_CHANNEL, "Connection Established with Node %d Port %d\n",
                package->src, tcpPack->srcPort);
        }
        
        // Update last acknowledged (data acknowledgment)
        if(tcpPack->ack > sock->lastAck){
            uint16_t bytesAcked;
            uint16_t oldUnacked;
            uint16_t newUnacked;
            uint8_t oldCwnd;
            
            bytesAcked = tcpPack->ack - sock->lastAck;
            oldUnacked = sock->lastSent - sock->lastAck;
            oldCwnd = sock->cwnd;
            sock->lastAck = tcpPack->ack;
            newUnacked = sock->lastSent - sock->lastAck;
            
            dbg(TRANSPORT_CHANNEL, "[ACK] Ack Received from Node %d for Port %d (ack=%d, %d bytes acknowledged)\n", 
                package->src, tcpPack->srcPort, tcpPack->ack, bytesAcked);
            
            dbg(TRANSPORT_CHANNEL, "[WINDOW] fd=%d: ACK received, ack=%d, freed %d bytes, unacked %d->%d\n", 
                fd, tcpPack->ack, bytesAcked, oldUnacked, newUnacked);
            
            // Congestion Control - New ACK (not duplicate)
            sock->dupAckCount = 0;  // Reset duplicate ACK counter
            
            if(sock->cwnd < sock->ssthresh){
                // Slow Start: exponential growth - increase cwnd by 1 for each ACK
                sock->cwnd++;
                if(sock->cwnd > MAX_WINDOW_SIZE){
                    sock->cwnd = MAX_WINDOW_SIZE;
                }
                dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: SLOW START - cwnd %d->%d, ssthresh=%d\n",
                    fd, oldCwnd, sock->cwnd, sock->ssthresh);
            } else {
                // Congestion Avoidance: linear growth - increase cwnd by 1/cwnd for each ACK (additive increase)
                // Simplified: increase by 1 after cwnd ACKs received (approximate AIMD)
                static uint8_t acksSinceIncrease[MAX_NUM_OF_SOCKETS];
                acksSinceIncrease[fd]++;
                if(acksSinceIncrease[fd] >= sock->cwnd){
                    sock->cwnd++;
                    if(sock->cwnd > MAX_WINDOW_SIZE){
                        sock->cwnd = MAX_WINDOW_SIZE;
                    }
                    acksSinceIncrease[fd] = 0;
                    dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: AIMD INCREASE - cwnd %d->%d, ssthresh=%d\n",
                        fd, oldCwnd, sock->cwnd, sock->ssthresh);
                }
            }
            
            // Clear retransmit timer if all data acknowledged
            if(sock->lastAck >= sock->lastSent){
                awaitingAck[fd] = FALSE;
                dbg(TRANSPORT_CHANNEL, "[WINDOW] fd=%d: All data acknowledged, window clear\n", fd);
            } else {
                // Reset counter for remaining data
                retransmitCounter[fd] = 0;
            }
            
            // Check if in CLOSING state and all data is now acknowledged
            if(sock->state == CLOSING && sock->lastAck >= sock->lastWritten){
                // All data acknowledged - safe to send FIN now
                sendTCPPacket(fd, TCP_FLAG_FIN, sock->lastWritten, sock->nextExpected, NULL, 0);
                sock->state = CLOSED;
                sock->flag = 0;
                return;
            }
            
            // Try to send more data if available
            sendPendingData(fd);
        } else if(tcpPack->ack == sock->lastAck && sock->lastAck < sock->lastSent){
            // Duplicate ACK received
            sock->dupAckCount++;
            
            dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: Duplicate ACK #%d for ack=%d\n",
                fd, sock->dupAckCount, tcpPack->ack);
            
            // Fast Retransmit after 3 duplicate ACKs
            if(sock->dupAckCount == 3){
                uint8_t data[TCP_PAYLOAD_SIZE];
                uint16_t toSend;
                uint16_t offset;
                uint8_t oldCwnd;
                uint8_t oldSsthresh;
                
                oldCwnd = sock->cwnd;
                oldSsthresh = sock->ssthresh;
                
                // Multiplicative Decrease: reduce ssthresh and cwnd
                sock->ssthresh = sock->cwnd / 2;
                if(sock->ssthresh < 2){
                    sock->ssthresh = 2;
                }
                sock->cwnd = sock->ssthresh + 3;  // Fast recovery
                
                dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: FAST RETRANSMIT - cwnd %d->%d, ssthresh %d->%d\n",
                    fd, oldCwnd, sock->cwnd, oldSsthresh, sock->ssthresh);
                
                // Retransmit lost packet
                toSend = sock->lastSent - sock->lastAck;
                if(toSend > TCP_PAYLOAD_SIZE){
                    toSend = TCP_PAYLOAD_SIZE;
                }
                
                offset = sock->lastAck % SOCKET_BUFFER_SIZE;
                memcpy(data, &sock->sendBuff[offset], toSend);
                
                dbg(TRANSPORT_CHANNEL, "[RETRANSMIT] Fast Retransmit: seq=%d, %d bytes\n", 
                    sock->lastAck, toSend);
                
                sendTCPPacket(fd, TCP_FLAG_DATA, sock->lastAck, sock->nextExpected, data, toSend);
            }
        }
    }
    
    void handleDATA(pack* package, tcp_packet* tcpPack){
        socket_t fd;
        socket_store_t* sock;
        uint8_t dataLen = tcpPack->len;  // Use actual length from packet
        uint16_t i;
        
        fd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        
        if(fd == NULL_SOCKET){
            return;
        }
        
        sock = getSocket(fd);
        
        if(sock->state != ESTABLISHED){
            return;
        }
        
        // Check if in-order
        if(tcpPack->seq == sock->nextExpected){
            uint16_t buffUsed = sock->lastRcvd - sock->lastRead;
            uint16_t buffAvailable = SOCKET_BUFFER_SIZE - buffUsed;
            
            dbg(TRANSPORT_CHANNEL, "[BUFFER] Receive: fd=%d, seq=%d (in-order), len=%d, buffUsed=%d, buffAvailable=%d\n", 
                fd, tcpPack->seq, dataLen, buffUsed, buffAvailable);
            
            // Check if buffer has space
            if(sock->lastRcvd - sock->lastRead + dataLen <= SOCKET_BUFFER_SIZE){
                // Copy to receive buffer
                memcpy(&sock->rcvdBuff[sock->lastRcvd % SOCKET_BUFFER_SIZE], 
                       tcpPack->payload, dataLen);
                sock->lastRcvd += dataLen;
                sock->nextExpected += dataLen;
                
                // Update window
                sock->effectiveWindow = SOCKET_BUFFER_SIZE - (sock->lastRcvd - sock->lastRead);
                
                dbg(PROJECT3TGEN_CHANNEL, "Data Packet Arrived from Node %d for Port %d (seq=%d, %d bytes)\n", 
                    package->src, tcpPack->destPort, tcpPack->seq, dataLen);
            } else {
                dbg(PROJECT3TGEN_CHANNEL, "Buffer Full - Data Packet Dropped from Node %d\n", package->src);
            }
        } else {
            dbg(TRANSPORT_CHANNEL, "[DATA] Out-of-Order Data Packet from Node %d (seq=%d, expected=%d) - Dropped\n",
                package->src, tcpPack->seq, sock->nextExpected);
        }
        
        // Always send ACK with current nextExpected
        sendTCPPacket(fd, TCP_FLAG_ACK, sock->lastWritten, sock->nextExpected, NULL, 0);
    }
    
    void handleFIN(pack* package, tcp_packet* tcpPack){
        socket_t fd;
        socket_store_t* sock;
        
        dbg(PROJECT3TGEN_CHANNEL, "Fin Packet Arrived from Node %d for Port %d\n",
            package->src, tcpPack->destPort);
        
        fd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        
        if(fd == NULL_SOCKET){
            return;
        }
        
        sock = getSocket(fd);
        
        // Send FIN-ACK
        sendTCPPacket(fd, TCP_FLAG_FIN | TCP_FLAG_ACK, sock->lastWritten, tcpPack->seq + 1, NULL, 0);
        
        dbg(PROJECT3TGEN_CHANNEL, "Fin Ack Packet Sent to Node %d for Port %d\n",
            package->src, tcpPack->destPort);
        
        dbg(PROJECT3TGEN_CHANNEL, "Connection Closed with Node %d Port %d\n",
            package->src, tcpPack->destPort);
        
        // Close connection
        sock->state = CLOSED;
        sock->flag = 0;
    }
    
    void handleFINACK(pack* package, tcp_packet* tcpPack){
        socket_t fd;
        socket_store_t* sock;
        
        dbg(PROJECT3TGEN_CHANNEL, "Fin Ack Packet Arrived from Node %d for Port %d\n", 
            package->src, tcpPack->destPort);
        
        fd = findSocketByAddr(tcpPack->destPort, tcpPack->srcPort, package->src);
        
        if(fd == NULL_SOCKET){
            return;
        }
        
        sock = getSocket(fd);
        
        dbg(PROJECT3TGEN_CHANNEL, "Connection Closed with Node %d Port %d\n",
            package->src, tcpPack->destPort);
        
        // Close connection
        sock->state = CLOSED;
        sock->flag = 0;
    }
    
    // Helper Functions Implementation
    
    socket_t findListeningSocket(uint8_t port){
        int i;
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(sockets[i].flag == 1 && 
               sockets[i].state == LISTEN &&
               sockets[i].src == port){
                return (socket_t)i;
            }
        }
        return NULL_SOCKET;
    }
    
    void addPendingConnection(socket_t fd){
        int i;
        // Add to pending connections if not already there
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(pendingConnections[i] == fd){
                return; // Already in list
            }
            if(pendingConnections[i] == NULL_SOCKET){
                pendingConnections[i] = fd;
                numPendingConnections++;
                return;
            }
        }
    }
    
    socket_t getPendingConnection(){
        int i;
        socket_t fd;
        socket_store_t* sock;
        
        // Find first established connection in pending list
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            fd = pendingConnections[i];
            if(fd != NULL_SOCKET){
                sock = getSocket(fd);
                if(sock != NULL && sock->state == ESTABLISHED){
                    // Remove from pending list
                    pendingConnections[i] = NULL_SOCKET;
                    numPendingConnections--;
                    return fd;
                }
            }
        }
        return NULL_SOCKET;
    }
    
    void sendPendingData(socket_t fd){
        socket_store_t* sock = getSocket(fd);
        uint8_t data[TCP_PAYLOAD_SIZE];
        uint16_t toSend;
        uint16_t offset;
        uint16_t unackedBytes;
        uint16_t windowBytes;
        
        if(sock == NULL || (sock->state != ESTABLISHED && sock->state != CLOSING)){
            return;
        }
        
        // Calculate unacknowledged bytes in flight
        unackedBytes = sock->lastSent - sock->lastAck;
        
        // Calculate window limit using congestion window (cwnd * TCP_PAYLOAD_SIZE)
        // Also respect MAX_WINDOW_SIZE and receiver's advertised window
        windowBytes = sock->cwnd * TCP_PAYLOAD_SIZE;
        if(windowBytes > MAX_WINDOW_SIZE * TCP_PAYLOAD_SIZE){
            windowBytes = MAX_WINDOW_SIZE * TCP_PAYLOAD_SIZE;
        }
        
        dbg(TRANSPORT_CHANNEL, "[WINDOW] fd=%d: unacked=%d/%d bytes, cwnd=%d pkts, ssthresh=%d, lastSent=%d, lastAck=%d, pending=%d\n", 
            fd, unackedBytes, windowBytes, sock->cwnd, sock->ssthresh, sock->lastSent, sock->lastAck, sock->lastWritten - sock->lastSent);
        
        // Send packets while within window and have data to send
        while(unackedBytes < windowBytes && sock->lastWritten > sock->lastSent){
            // Calculate amount to send (up to one packet)
            toSend = sock->lastWritten - sock->lastSent;
            if(toSend > TCP_PAYLOAD_SIZE){
                toSend = TCP_PAYLOAD_SIZE;  
            }
            
            // Copy data from send buffer
            offset = sock->lastSent % SOCKET_BUFFER_SIZE;
            memcpy(data, &sock->sendBuff[offset], toSend);
            
            // Send data packet
            dbg(TRANSPORT_CHANNEL, "[DATA] Data Packet Sent to Node %d for Port %d (seq=%d, %d bytes, window=%d/%d)\n", 
                sock->dest.addr, sock->dest.port, sock->lastSent, toSend, unackedBytes, windowBytes);
            
            dbg(TRANSPORT_CHANNEL, "[WINDOW] fd=%d: Sending packet seq=%d, len=%d, new unacked will be %d/%d\n", 
                fd, sock->lastSent, toSend, unackedBytes + toSend, windowBytes);
            
            sendTCPPacket(fd, TCP_FLAG_DATA, sock->lastSent, sock->nextExpected, data, toSend);
            
            sock->lastSent += toSend;
            unackedBytes += toSend;
            
            // Start retransmit timer if first packet in window
            if(!awaitingAck[fd]){
                awaitingAck[fd] = TRUE;
                retransmitCounter[fd] = 0;
            }
        }
    }
    
    // Timer Events
    
    event void ConnectionTimer.fired(){
        // Handle connection timeouts
    }
    
    event void RetransmitTimer.fired(){
        // Check all sockets for retransmission timeouts
        int i;
        socket_store_t* sock;
        
        // First, check for handshake timeouts (SYN and SYN-ACK retransmission)
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(awaitingHandshake[i] && sockets[i].flag){
                sock = &sockets[i];
                handshakeCounter[i]++;
                
                // Check if handshake timeout occurred
                if(handshakeCounter[i] >= HANDSHAKE_TIMEOUT_TICKS){
                    // Check if we've exceeded max retries
                    if(handshakeRetries[i] >= MAX_HANDSHAKE_RETRIES){
                        // Give up on connection
                        dbg(PROJECT3TGEN_CHANNEL, "Connection Failed with Node %d Port %d (Handshake Timeout)\n",
                            sock->dest.addr, sock->dest.port);
                        
                        dbg(TRANSPORT_CHANNEL, "[HANDSHAKE] fd=%d: Connection failed after %d retries\n",
                            i, handshakeRetries[i]);
                        
                        // Close the socket
                        sock->state = CLOSED;
                        sock->flag = 0;
                        awaitingHandshake[i] = FALSE;
                        handshakeCounter[i] = 0;
                        handshakeRetries[i] = 0;
                    } else {
                        // Retransmit handshake packet
                        handshakeRetries[i]++;
                        handshakeCounter[i] = 0;  // Reset timer
                        
                        if(sock->state == SYN_SENT){
                            // Retransmit SYN
                            dbg(TRANSPORT_CHANNEL, "[HANDSHAKE] Retransmitting SYN to Node %d Port %d (attempt %d/%d)\n",
                                sock->dest.addr, sock->dest.port, handshakeRetries[i], MAX_HANDSHAKE_RETRIES);
                            
                            sendTCPPacket((socket_t)i, TCP_FLAG_SYN, 0, 0, NULL, 0);
                            
                        } else if(sock->state == SYN_RCVD){
                            // Retransmit SYN-ACK
                            dbg(TRANSPORT_CHANNEL, "[HANDSHAKE] Retransmitting SYN-ACK to Node %d Port %d (attempt %d/%d)\n",
                                sock->dest.addr, sock->dest.port, handshakeRetries[i], MAX_HANDSHAKE_RETRIES);
                            
                            sendTCPPacket((socket_t)i, TCP_FLAG_SYN | TCP_FLAG_ACK, 0, sock->nextExpected, NULL, 0);
                        }
                    }
                }
            }
        }
        
        // Then check for data retransmission timeouts
        for(i = 0; i < MAX_NUM_OF_SOCKETS; i++){
            if(awaitingAck[i] && sockets[i].flag && 
               (sockets[i].state == ESTABLISHED || sockets[i].state == CLOSING)){
                sock = &sockets[i];
                retransmitCounter[i]++;
                
                // Check if timeout occurred
                if(retransmitCounter[i] >= RETRANSMIT_TIMEOUT_TICKS){
                    // Timeout - retransmit unacknowledged data
                    uint8_t data[TCP_PAYLOAD_SIZE];
                    uint16_t toSend;
                    uint16_t offset;
                    uint8_t oldCwnd;
                    uint8_t oldSsthresh;
                    
                    if(sock->lastAck < sock->lastSent){
                        dbg(TRANSPORT_CHANNEL, "[TIMEOUT] Retransmission Timeout for Node %d Port %d (seq=%d)\n",
                            sock->dest.addr, sock->dest.port, sock->lastAck);
                        
                        // Congestion Control on Timeout: Multiplicative Decrease
                        oldCwnd = sock->cwnd;
                        oldSsthresh = sock->ssthresh;
                        sock->ssthresh = sock->cwnd / 2;
                        if(sock->ssthresh < 2){
                            sock->ssthresh = 2;
                        }
                        sock->cwnd = INITIAL_CWND;  // Reset to slow start
                        sock->dupAckCount = 0;
                        
                        dbg(TRANSPORT_CHANNEL, "[CONGESTION] fd=%d: TIMEOUT - cwnd %d->%d, ssthresh %d->%d (restart slow start)\n",
                            i, oldCwnd, sock->cwnd, oldSsthresh, sock->ssthresh);
                        
                        // Retransmit from lastAck
                        toSend = sock->lastSent - sock->lastAck;
                        if(toSend > TCP_PAYLOAD_SIZE){
                            toSend = TCP_PAYLOAD_SIZE;
                        }
                        
                        offset = sock->lastAck % SOCKET_BUFFER_SIZE;
                        memcpy(data, &sock->sendBuff[offset], toSend);
                        
                        sendTCPPacket((socket_t)i, TCP_FLAG_DATA, sock->lastAck, sock->nextExpected, data, toSend);
                        
                        // Reset counter
                        retransmitCounter[i] = 0;
                    } else {
                        // All data acknowledged
                        awaitingAck[i] = FALSE;
                    }
                }
            }
        }
    }
}
