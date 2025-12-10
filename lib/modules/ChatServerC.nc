configuration ChatServerC{
    provides interface ChatServer;
}

implementation{
    components ChatServerP;
    ChatServer = ChatServerP.ChatServer;
    
    components TransportC;
    ChatServerP.Transport -> TransportC;
    
    components new TimerMilliC() as AcceptTimer;
    ChatServerP.AcceptTimer -> AcceptTimer;
    
    components new TimerMilliC() as ReadTimer;
    ChatServerP.ReadTimer -> ReadTimer;
}
