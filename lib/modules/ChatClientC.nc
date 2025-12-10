configuration ChatClientC{
    provides interface ChatClient;
}

implementation{
    components ChatClientP;
    ChatClient = ChatClientP.ChatClient;
    
    components TransportC;
    ChatClientP.Transport -> TransportC;
    
    components new TimerMilliC() as ReadTimer;
    ChatClientP.ReadTimer -> ReadTimer;
}
