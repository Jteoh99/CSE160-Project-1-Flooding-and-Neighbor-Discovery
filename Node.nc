/*
 * ANDES Lab - University of California, Merced
 * This class provides the basic functions of a network node.
 *
 * @author UCM ANDES Lab
 * @date   2013/09/03
 *
 * docker run --rm -it --mount type=bind,source="C:\Users\jteoh\Dropbox\PC\Documents\GitHub\CSE160\CSE160 Project 1 Flooding and Neighbor Discovery",target=/workspace -w /workspace ucmercedandeslab/tinyos_debian:latest /bin/bash
 * make micaz sim
 */
#include <Timer.h>
#include "includes/command.h"
#include "includes/packet.h"
#include "includes/CommandMsg.h"
#include "includes/sendInfo.h"
#include "includes/channels.h"
#include "includes/protocol.h"
#include "includes/socket.h"
#include "includes/tcp.h"

module Node{
   uses interface Boot;

   uses interface SplitControl as AMControl;
   // Remove Receive interface
   // FloodingC handles all packet reception

   uses interface SimpleSend as Sender;

   uses interface CommandHandler;

   uses interface Flooding;
   uses interface NeighborDiscover;
   uses interface LinkState;
   uses interface Transport;
   uses interface Timer<TMilli> as TestServerTimer;
   uses interface Timer<TMilli> as TestClientTimer;
   uses interface ChatClient;
   uses interface ChatServer;
}

implementation{
   pack sendPackage;
   uint16_t sequenceNum = 0;
   
   // TCP/Transport state variables
   socket_t serverSocket = NULL_SOCKET;
   socket_t clientSocket = NULL_SOCKET;
   socket_t acceptedSockets[MAX_NUM_OF_SOCKETS];
   uint8_t numAcceptedSockets = 0;
   uint16_t clientTransferAmount = 0;
   uint16_t clientDataCounter = 0;
   uint16_t serverBytesReceived = 0;

   // Prototypes
   void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);

   event void Boot.booted(){
      call AMControl.start();

      //dbg(GENERAL_CHANNEL, "Node booted and wiring check\n");
   }

   event void AMControl.startDone(error_t err){
      if(err == SUCCESS){
         call NeighborDiscover.findNeighbors();
         call NeighborDiscover.printNeighbors();
         call Flooding.start(); // Start the flooding module
         call LinkState.start(); // Start the link state routing
      }else{
         //Retry until successful
         call AMControl.start();
      }
   }

   event void AMControl.stopDone(error_t err){}

   // Remove Receive.receive event - FloodingC handles all packet reception now

   event void CommandHandler.ping(uint16_t destination, uint8_t *payload){
      uint16_t nextHop;
      
      dbg(GENERAL_CHANNEL, ">>> PING PREP: Node %hu preparing to ping Node %hu\n", 
          TOS_NODE_ID, destination);
      
      makePack(&sendPackage, TOS_NODE_ID, destination, 30, PROTOCOL_PING, sequenceNum++, payload, PACKET_MAX_PAYLOAD_SIZE);
      
      // Check if we have a route to the destination
      if (call LinkState.hasRoute(destination)) {
         nextHop = call LinkState.getNextHop(destination);
         dbg(GENERAL_CHANNEL, ">>> LINK-STATE ROUTE: to %hu via next-hop %hu\n", 
             destination, nextHop);
         call LinkState.route(&sendPackage, nextHop);
      } else {
         // No route available - fall back to flooding
         uint16_t* neighbors;
         uint8_t numNeighbors;
         
         neighbors = call NeighborDiscover.getNeighbors();
         numNeighbors = call NeighborDiscover.getNumNeighbors();
         
         if (numNeighbors > 0) {
            dbg(GENERAL_CHANNEL, ">>> FLOODING: No route to %hu, using flooding\n", destination);
            call Flooding.send(&sendPackage, 0); // dest parameter ignored, floods to all neighbors
         } else {
            dbg(GENERAL_CHANNEL, "!! ERROR: No neighbors to reach %hu\n", destination);
         }
      }
   }

   event void CommandHandler.printNeighbors(){
      // Call the NeighborDiscover interface to print neighbors
      call NeighborDiscover.printNeighbors();
   }

   event void CommandHandler.printRouteTable(){
      // Print link-state routing table
      call LinkState.printRoutingTable();
   }

   event void CommandHandler.printLinkState(){
      // Print link-state advertisements
      call LinkState.printLinkState();
   }

   event void CommandHandler.printDistanceVector(){}

   event void CommandHandler.setTestServer(uint8_t port){
      socket_addr_t addr;
      
      dbg(PROJECT3TGEN_CHANNEL, "Test Server Started on Port %d\n", port);
      
      // Create socket
      serverSocket = call Transport.socket();
      if(serverSocket == NULL_SOCKET){
         return;
      }
      
      // Bind to port
      addr.port = port;
      addr.addr = TOS_NODE_ID;
      
      if(call Transport.bind(serverSocket, &addr) == FAIL){
         return;
      }
      
      // Listen for connections
      if(call Transport.listen(serverSocket) == FAIL){
         return;
      }
      
      // Start timer to periodically accept connections and read data
      call TestServerTimer.startPeriodic(1000);
   }

   event void CommandHandler.setTestClient(uint16_t dest, uint8_t srcPort, uint8_t destPort, uint16_t transfer){
      socket_addr_t srcAddr, destAddr;
      
      dbg(PROJECT3TGEN_CHANNEL, "Test Client Started - Target Node %d Port %d, Transfer %d bytes\n", dest, destPort, transfer);
      
      // Create socket
      clientSocket = call Transport.socket();
      if(clientSocket == NULL_SOCKET){
         return;
      }
      
      // Bind to source port
      srcAddr.port = srcPort;
      srcAddr.addr = TOS_NODE_ID;
      
      if(call Transport.bind(clientSocket, &srcAddr) == FAIL){
         return;
      }
      
      // Set destination
      destAddr.port = destPort;
      destAddr.addr = dest;
      
      // Store transfer amount
      clientTransferAmount = transfer;
      clientDataCounter = 0;
      
      // Connect to server
      if(call Transport.connect(clientSocket, &destAddr) == FAIL){
         return;
      }
      
      // Start timer to send data
      call TestClientTimer.startPeriodic(500);
   }

   event void CommandHandler.setClientClose(uint8_t clientAddr, uint8_t dest, uint8_t srcPort, uint8_t destPort){
      socket_t fd;
      int i;
      
      dbg(PROJECT3TGEN_CHANNEL, "Client Close Requested for Connection to Node %d Port %d\n", dest, destPort);
      
      // Find the socket matching the parameters
      // For now, we'll use the clientSocket if it matches
      if(clientSocket != NULL_SOCKET){
         call Transport.close(clientSocket);
         clientSocket = NULL_SOCKET;
      }
   }

   event void CommandHandler.setAppServer(){
      dbg(TRANSPORT_CHANNEL, "[CHAT] Starting chat server on port 41\n");
      call ChatServer.start(41);
   }

   event void CommandHandler.setAppClient(){}
   
   // Chat command handlers
   event void CommandHandler.hello(uint8_t* username, uint8_t usernameLen, uint8_t clientPort){
      username[usernameLen] = '\0';
      dbg(TRANSPORT_CHANNEL, "[CHAT] Client connecting as %s on port %d\n", username, clientPort);
      call ChatClient.connect(username, usernameLen, clientPort);
   }
   
   event void CommandHandler.msg(uint8_t* message, uint8_t messageLen){
      message[messageLen] = '\0';
      dbg(TRANSPORT_CHANNEL, "[CHAT] Sending broadcast message: %s\n", message);
      call ChatClient.sendMessage(message, messageLen);
   }
   
   event void CommandHandler.whisper(uint8_t* username, uint8_t usernameLen, uint8_t* message, uint8_t messageLen){
      username[usernameLen] = '\0';
      message[messageLen] = '\0';
      dbg(TRANSPORT_CHANNEL, "[CHAT] Sending whisper to %s: %s\n", username, message);
      call ChatClient.whisper(username, usernameLen, message, messageLen);
   }
   
   event void CommandHandler.listusr(){
      dbg(TRANSPORT_CHANNEL, "[CHAT] Requesting user list\n");
      call ChatClient.listUsers();
   }
   
   // Chat client events
   event void ChatClient.connected(){
      dbg(TRANSPORT_CHANNEL, "[CHAT] Connected to server\n");
   }
   
   event void ChatClient.disconnected(){
      dbg(TRANSPORT_CHANNEL, "[CHAT] Disconnected from server\n");
   }
   
   event void ChatClient.messageReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen){
      dbg(TRANSPORT_CHANNEL, "[CHAT] %s: %s\n", sender, message);
   }
   
   event void ChatClient.whisperReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen){
      dbg(TRANSPORT_CHANNEL, "[CHAT] %s whispers: %s\n", sender, message);
   }
   
   event void ChatClient.userListReceived(uint8_t* userList, uint8_t listLen){
      dbg(TRANSPORT_CHANNEL, "[CHAT] Users online: %s\n", userList);
   }
   
   // Chat server events
   event void ChatServer.clientConnected(uint8_t* username, uint8_t usernameLen, uint16_t nodeAddr){
      dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Client connected: %s from node %d\n", username, nodeAddr);
   }
   
   event void ChatServer.clientDisconnected(uint8_t* username, uint8_t usernameLen){
      dbg(TRANSPORT_CHANNEL, "[CHAT SERVER] Client disconnected: %s\n", username);
   }

   // Handle LinkState packets received through flooding
   event void Flooding.linkStateReceived(pack *packet) {
      call LinkState.receive(packet);
   }

   // Handle packet routing requests from flooding module
   event uint16_t Flooding.routePacket(pack *packet) {
      if (call LinkState.hasRoute(packet->dest)) {
         uint16_t nextHop = call LinkState.getNextHop(packet->dest);
         dbg(GENERAL_CHANNEL, ">>> ROUTING: [%hu->%hu] via next-hop %hu\n", 
             packet->src, packet->dest, nextHop);
         return nextHop;
      }
      dbg(GENERAL_CHANNEL, ">>> NO ROUTE: [%hu->%hu] will use flooding\n", 
          packet->src, packet->dest);
      // Return invalid route to indicate flooding should be used
      return 0xFFFF;
   }

   // Handle neighbor changes - trigger LSA updates
   event void NeighborDiscover.neighborsChanged() {
      call LinkState.updateLinkState();
   }
   
   // Handle TCP packets received through flooding
   event void Flooding.tcpReceived(pack *packet) {
      call Transport.receive(packet);
   }
   
   // Test server timer - accept connections and read data
   event void TestServerTimer.fired(){
      socket_t newSocket;
      uint8_t buffer[128];
      uint8_t totalBuffer[256]; // Store all received data
      uint16_t bytesRead;
      uint16_t totalRead = 0;
      int i, j;
      
      // Try to accept new connection
      newSocket = call Transport.accept(serverSocket);
      if(newSocket != NULL_SOCKET){
         dbg(PROJECT3TGEN_CHANNEL, "Connection Accepted on Socket %d\n", newSocket);
         acceptedSockets[numAcceptedSockets++] = newSocket;
      }
      
      // Read from all accepted sockets
      for(i = 0; i < numAcceptedSockets; i++){
         totalRead = 0;
         
         // Read all available data
         do {
            bytesRead = call Transport.read(acceptedSockets[i], buffer, 128);
            if(bytesRead > 0){
               // Copy to total buffer
               for(j = 0; j < bytesRead && totalRead + j < 256; j++){
                  totalBuffer[totalRead + j] = buffer[j];
               }
               totalRead += bytesRead;
               serverBytesReceived += bytesRead;
            }
         } while(bytesRead > 0);
         
         // Print complete dataset if we received data
         if(totalRead > 0){
            dbg(PROJECT3TGEN_CHANNEL, "Data Received (%d bytes): ", totalRead);
            for(j = 0; j < totalRead && j < 40; j += 2){
               if(j + 1 < totalRead){
                  uint16_t value = (totalBuffer[j] << 8) | totalBuffer[j+1];
                  dbg_clear(PROJECT3TGEN_CHANNEL, "%d ", value);
               }
            }
            if(totalRead > 40) dbg_clear(PROJECT3TGEN_CHANNEL, "...");
            dbg_clear(PROJECT3TGEN_CHANNEL, "\n");
         }
      }
   }
   
   // Test client timer - write data
   event void TestClientTimer.fired(){
      uint8_t buffer[20];
      uint16_t bytesToWrite;
      uint16_t bytesWritten;
      int i;
      
      if(clientDataCounter >= clientTransferAmount){
         // All data sent
         call TestClientTimer.stop();
         dbg(PROJECT3TGEN_CHANNEL, "Transfer Complete: %d bytes sent\n", clientTransferAmount);
         
         // Close the connection
         call Transport.close(clientSocket);
         return;
      }
      
      // Prepare data to send (16-bit integers)
      bytesToWrite = (clientTransferAmount - clientDataCounter) > 20 ? 20 : (clientTransferAmount - clientDataCounter);
      
      for(i = 0; i < bytesToWrite / 2; i++){
         uint16_t value = clientDataCounter / 2 + i;
         buffer[i*2] = (uint8_t)(value >> 8);
         buffer[i*2 + 1] = (uint8_t)(value & 0xFF);
      }
      
      // Write to socket
      bytesWritten = call Transport.write(clientSocket, buffer, bytesToWrite);
      
      if(bytesWritten > 0){
         clientDataCounter += bytesWritten;
      }
   }

   void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }
}
