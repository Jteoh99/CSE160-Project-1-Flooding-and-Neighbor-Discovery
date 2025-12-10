/**
 * @author UCM ANDES Lab
 * $Author: abeltran2 $
 * $LastChangedDate: 2014-08-31 16:06:26 -0700 (Sun, 31 Aug 2014) $
 *
 */


#include "../../includes/CommandMsg.h"
#include "../../includes/command.h"
#include "../../includes/channels.h"

module CommandHandlerP{
   provides interface CommandHandler;
   uses interface Receive;
   uses interface Pool<message_t>;
   uses interface Queue<message_t*>;
   uses interface Packet;
}

implementation{
    task void processCommand(){
        if(! call Queue.empty()){
            CommandMsg *msg;
            uint8_t commandID;
            uint8_t* buff;
            message_t *raw_msg;
            void *payload;

            // Pop message out of queue.
            raw_msg = call Queue.dequeue();
            payload = call Packet.getPayload(raw_msg, sizeof(CommandMsg));

            // Check to see if the packet is valid.
            if(!payload){
                call Pool.put(raw_msg);
                post processCommand();
                return;
            }
            // Change it to our type.
            msg = (CommandMsg*) payload;

            // NEIGHBOR_CHANNEL requirement: notify when command packet is issued
            dbg(NEIGHBOR_CHANNEL, "COMMAND_ISSUED: Node %hu received command packet (id=%hu)\n", 
                TOS_NODE_ID, msg->id);
            buff = (uint8_t*) msg->payload;
            commandID = msg->id;

            //Find out which command was called and call related command
            switch(commandID){
            // A ping will have the destination of the packet as the first
            // value and the string in the remainder of the payload
            case CMD_PING:
                dbg(NEIGHBOR_CHANNEL, "PING_COMMAND: Node %hu executing ping to destination %hu\n", 
                    TOS_NODE_ID, buff[0]);
                signal CommandHandler.ping(buff[0], &buff[1]);
                break;

            case CMD_NEIGHBOR_DUMP:
                dbg(NEIGHBOR_CHANNEL, "NEIGHBOR_DUMP_COMMAND: Node %hu executing neighbor dump\n", 
                    TOS_NODE_ID);
                signal CommandHandler.printNeighbors();
                break;

            case CMD_LINKSTATE_DUMP:
                signal CommandHandler.printLinkState();
                break;

            case CMD_ROUTETABLE_DUMP:
                signal CommandHandler.printRouteTable();
                break;

            case CMD_TEST_CLIENT:
                // Payload format: dest(1) srcPort(1) destPort(1) transfer(2)
                {
                    uint16_t dest = buff[0];
                    uint8_t srcPort = buff[1];
                    uint8_t destPort = buff[2];
                    uint16_t transfer = (buff[3] << 8) | buff[4];
                    signal CommandHandler.setTestClient(dest, srcPort, destPort, transfer);
                }
                break;

            case CMD_TEST_SERVER:
                // Payload format: port(1)
                {
                    uint8_t port = buff[0];
                    signal CommandHandler.setTestServer(port);
                }
                break;

            case CMD_CLIENT_CLOSE:
                // Payload format: clientAddr(1) dest(1) srcPort(1) destPort(1)
                {
                    uint8_t clientAddr = buff[0];
                    uint8_t dest = buff[1];
                    uint8_t srcPort = buff[2];
                    uint8_t destPort = buff[3];
                    signal CommandHandler.setClientClose(clientAddr, dest, srcPort, destPort);
                }
                break;
            
            case CMD_HELLO:
                // Payload format: usernameLen(1) username(var) clientPort(1)
                {
                    uint8_t usernameLen = buff[0];
                    uint8_t* username = &buff[1];
                    uint8_t clientPort = buff[1 + usernameLen];
                    signal CommandHandler.hello(username, usernameLen, clientPort);
                }
                break;
            
            case CMD_MSG:
                // Payload format: messageLen(1) message(var)
                {
                    uint8_t messageLen = buff[0];
                    uint8_t* message = &buff[1];
                    signal CommandHandler.msg(message, messageLen);
                }
                break;
            
            case CMD_WHISPER:
                // Payload format: usernameLen(1) username(var) messageLen(1) message(var)
                {
                    uint8_t usernameLen = buff[0];
                    uint8_t* username = &buff[1];
                    uint8_t messageLen = buff[1 + usernameLen];
                    uint8_t* message = &buff[2 + usernameLen];
                    signal CommandHandler.whisper(username, usernameLen, message, messageLen);
                }
                break;
            
            case CMD_LISTUSR:
                signal CommandHandler.listusr();
                break;
            
            case CMD_APP_SERVER:
                signal CommandHandler.setAppServer();
                break;

            default:
                dbg(COMMAND_CHANNEL, "CMD_ERROR: \"%d\" does not match any known commands.\n", msg->id);
                break;
            }
            call Pool.put(raw_msg);
        }

        if(! call Queue.empty()){
            post processCommand();
        }
    }
    event message_t* Receive.receive(message_t* raw_msg, void* payload, uint8_t len){
        if (! call Pool.empty()){
            call Queue.enqueue(raw_msg);
            post processCommand();
            return call Pool.get();
        }
        return raw_msg;
    }
}
