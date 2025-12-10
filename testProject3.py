from TestSim import TestSim

def main():
    # Create simulation
    s = TestSim()
    
    # Load topology (TestSim.py adds 'topo/' prefix automatically)
    s.loadTopo("example.topo")
    
    # Load noise model (TestSim.py adds 'noise/' prefix automatically)
    s.loadNoise("no_noise.txt")
    
    # Enable Project3TGen channel for debug output
    s.addChannel("Project3TGen")
    
    # Boot all nodes
    s.bootAll()
    
    # Wait for boot
    s.runTime(10)
    
    # Initialize neighbor discovery for all nodes in example.topo (9 nodes)
    for i in range(1, 10):
        s.neighborDMP(i)
    
    s.runTime(50)
    
    # Initialize routing for all nodes
    for i in range(1, 10):
        s.routeDMP(i)
    
    s.runTime(100)
    
    print("Network initialized. Starting TCP test...\n")
    
    # Start server on Node 2, Port 80
    print("Starting Test Server")
    s.cmdTestServer(2, 80)
    
    # Wait for server to be ready
    s.runTime(5)
    
    # Start client on Node 1, connecting to Node 2:80, transfer 100 bytes
    print("\nStarting Test Client")
    s.cmdTestClient(1, 2, 41, 80, 100)
    
    # Run for sufficient time to complete transfer
    print("\nRunning Transfer")
    s.runTime(60)
    
    # Close connection
    print("\nClosing Connection")
    s.cmdClientClose(1, 2, 41, 80)
    
    # Wait for graceful close
    s.runTime(5)
    
    print("\nTest Complete")

if __name__ == '__main__':
    main()
