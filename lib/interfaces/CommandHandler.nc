interface CommandHandler{
   // Events
   event void ping(uint16_t destination, uint8_t *payload);
   event void printNeighbors();
   event void printRouteTable();
   event void printLinkState();
   event void printDistanceVector();
   event void setTestServer(uint8_t port);
   event void setTestClient(uint16_t dest, uint8_t srcPort, uint8_t destPort, uint16_t transfer);
   event void setClientClose(uint8_t clientAddr, uint8_t dest, uint8_t srcPort, uint8_t destPort);
   event void setAppServer();
   event void setAppClient();
   
   // Chat commands
   event void hello(uint8_t* username, uint8_t usernameLen, uint8_t clientPort);
   event void msg(uint8_t* message, uint8_t messageLen);
   event void whisper(uint8_t* username, uint8_t usernameLen, uint8_t* message, uint8_t messageLen);
   event void listusr();
}
