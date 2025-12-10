interface ChatServer{
    command error_t start(uint8_t port);
    command error_t stop();
    
    event void clientConnected(uint8_t* username, uint8_t usernameLen, uint16_t nodeAddr);
    event void clientDisconnected(uint8_t* username, uint8_t usernameLen);
}
