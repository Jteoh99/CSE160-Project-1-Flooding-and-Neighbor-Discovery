#ifndef __CHAT_H__
#define __CHAT_H__

// Chat protocol constants
enum{
    CHAT_MAX_USERNAME = 20,
    CHAT_MAX_MESSAGE = 100,
    CHAT_MAX_CLIENTS = 10,
    CHAT_SERVER_PORT = 41,
    CHAT_PROTOCOL_OVERHEAD = 4,  // For message type markers
};

// Chat message types
enum{
    CHAT_MSG_HELLO = 1,
    CHAT_MSG_BROADCAST = 2,
    CHAT_MSG_WHISPER = 3,
    CHAT_MSG_LISTUSR = 4,
    CHAT_MSG_LISTUSR_REPLY = 5,
};

// Structure to track connected clients on server
typedef struct chat_client_t{
    uint8_t username[CHAT_MAX_USERNAME];
    uint8_t usernameLen;
    socket_t fd;
    uint16_t nodeAddr;
    uint8_t port;
    bool active;
    // Message buffering for partial TCP reads
    uint8_t messageBuffer[CHAT_MAX_MESSAGE * 2];
    uint16_t bufferLen;
} chat_client_t;

#endif
