#ifndef __TCP_H__
#define __TCP_H__

#include "socket.h"
#include "packet.h"

// TCP Flags
enum{
    TCP_FLAG_SYN = 0x01,
    TCP_FLAG_ACK = 0x02,
    TCP_FLAG_FIN = 0x04,
    TCP_FLAG_DATA = 0x08,
};

// Define payload size to fit in packet payload
// Use 10 bytes (even number) to align with 2-byte integer encoding
enum{
    TCP_HEADER_SIZE = 9,  // srcPort(1) + destPort(1) + seq(2) + ack(2) + flags(1) + window(1) + len(1)
    TCP_PAYLOAD_SIZE = 10,  // 10 bytes (even number for 16-bit integer alignment)
};

// TCP Packet Structure
typedef nx_struct tcp_packet{
    nx_uint8_t srcPort;
    nx_uint8_t destPort;
    nx_uint16_t seq;              // Sequence number (bytes)
    nx_uint16_t ack;              // Acknowledgment number (bytes)
    nx_uint8_t flags;             // SYN, ACK, FIN, DATA flags
    nx_uint8_t advertisedWindow;  // Flow control window
    nx_uint8_t len;               // Actual payload length
    nx_uint8_t payload[TCP_PAYLOAD_SIZE];  // Data payload (11 bytes)
} tcp_packet;

#endif

