interface ChatClient{
    command error_t connect(uint8_t* username, uint8_t usernameLen, uint8_t clientPort);
    command error_t sendMessage(uint8_t* message, uint8_t messageLen);
    command error_t whisper(uint8_t* username, uint8_t usernameLen, uint8_t* message, uint8_t messageLen);
    command error_t listUsers();
    command error_t disconnect();
    
    event void messageReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen);
    event void whisperReceived(uint8_t* sender, uint8_t senderLen, uint8_t* message, uint8_t messageLen);
    event void userListReceived(uint8_t* userList, uint8_t listLen);
    event void connected();
    event void disconnected();
}
