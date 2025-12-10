from TestSim import TestSim

def main():
    # Get simulation ready to run.
    s = TestSim();

    # Before we do anything, lets simulate the network off.
    s.runTime(1);

    # Load the the layout of the network.
    s.loadTopo("tuna-melt.topo");

    # Add a noise model to all of the motes.
    s.loadNoise("no_noise.txt");

    # Turn on all of the sensors.
    s.bootAll();

    # Add transport channel for debugging
    s.addChannel(s.TRANSPORT_CHANNEL);

    # Let network initialize (routing happens automatically in background)
    s.runTime(100);
    
    print("=== Starting Chat Server on Node 1 ===")
    # Start chat server on Node 1, Port 41
    s.cmdAppServer(1);
    s.runTime(20);
    
    print("\n=== Connecting Clients ===")
    # Connect client on Node 2 as "alice" with port 10
    s.cmdHello(2, "alice", 10);
    s.runTime(50);
    
    # Connect client on Node 3 as "bob" with port 11
    s.cmdHello(3, "bob", 11);
    s.runTime(100);
    
    print("\n=== Testing Broadcast ===")
    # Alice sends a broadcast message
    s.cmdMsg(2, "Hello!");
    s.runTime(50);
    
    print("\n=== Testing Whisper ===")
    # Alice whispers to Bob
    s.cmdWhisper(2, "bob", "Hi!");
    s.runTime(50);
    
    print("\n=== Testing User List ===")
    # Alice requests user list
    s.cmdListUsr(2);
    s.runTime(50);
    
    print("\n=== Chat Test Complete ===")

if __name__ == '__main__':
    main()
