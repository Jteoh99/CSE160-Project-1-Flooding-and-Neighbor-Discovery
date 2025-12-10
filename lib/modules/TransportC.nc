/**
 * TransportC.nc
 * 
 * Configuration for Transport module
 */

configuration TransportC{
    provides interface Transport;
}

implementation{
    components TransportP;
    Transport = TransportP.Transport;
    
    // Wire Boot
    components MainC;
    TransportP.Boot -> MainC.Boot;
    
    // SimpleSend for sending TCP packets - use AM_FLOODING channel so packets are received by FloodingC
    components new SimpleSendC(AM_FLOODING) as TCPSend;
    TransportP.SimpleSend -> TCPSend;
    
    // Timers for connection and retransmission
    components new TimerMilliC() as ConnectionTimer;
    components new TimerMilliC() as RetransmitTimer;
    TransportP.ConnectionTimer -> ConnectionTimer;
    TransportP.RetransmitTimer -> RetransmitTimer;
    
    // Random for sequence numbers
    components RandomC;
    TransportP.Random -> RandomC.Random;
}
