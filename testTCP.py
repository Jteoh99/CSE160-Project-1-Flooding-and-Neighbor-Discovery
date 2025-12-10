from TestSim import TestSim

def main():
    # Create simulation
    s = TestSim()
    
    # Initialize simulation
    s.runTime(1)
    
    # Load topology and noise
    s.loadTopo("long_line.topo")
    s.loadNoise("no_noise.txt")
    
    # Boot all nodes
    s.bootAll()
    
    # Add channels for debugging
    s.addChannel(s.COMMAND_CHANNEL)
    s.addChannel(s.GENERAL_CHANNEL)
    s.addChannel(s.TRANSPORT_CHANNEL)
    s.addChannel(s.ROUTING_CHANNEL)
    s.addChannel(s.FLOODING_CHANNEL)
    
    # Phase 1: Let network stabilize (neighbor discovery + routing)
    print("Phase 1: Network initialization (30 seconds)")
    s.runTime(30)
    
    # Phase 2: Start TCP server on node 2, port 80
    print("\nPhase 2: Starting TCP server on Node 2, Port 80")
    s.cmdTestServer(2, 80)
    s.runTime(5)
    
    # Phase 3: Start TCP client on node 1
    # Connect to node 2, port 80, and transfer 100 bytes
    print("\nPhase 3: Starting TCP client on Node 1")
    print("  Client: srcPort=41, destAddr=2, destPort=80, transfer=100 bytes")
    s.cmdTestClient(1, 2, 41, 80, 100)
    
    print("\nPhase 4: Running test for 2 minutes to allow full transfer")
    s.runTime(120)
    
    print("\nTest Complete\n")

if __name__ == '__main__':
    main()
