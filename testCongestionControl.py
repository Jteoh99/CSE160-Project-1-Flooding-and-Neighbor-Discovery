from TestSim import TestSim

def main():
    # Create simulation
    s = TestSim()
    
    # Simulate network off initially
    s.runTime(1)
    
    # Load topology - use example.topo instead (simpler, known working topology)
    s.loadTopo("example.topo")
    
    # Load noise model
    s.loadNoise("no_noise.txt")
    
    # Boot all nodes
    s.bootAll()
    
    # Add the main channels
    s.addChannel(s.COMMAND_CHANNEL)
    s.addChannel(s.GENERAL_CHANNEL)
    
    # Enable channels for detailed congestion control debugging
    s.addChannel("Project3TGen")
    s.addChannel("Transport")  # Shows congestion control events
    
    # Let network initialize
    s.runTime(100)
    
    # Initialize neighbor discovery for all nodes in example.topo (9 nodes)
    for i in range(1, 10):
        s.neighborDMP(i)
    
    # Wait for neighbor discovery to complete
    s.runTime(100)
    
    # Initialize routing for all nodes
    for i in range(1, 10):
        s.routeDMP(i)
    
    # Wait for routing tables to converge
    s.runTime(100)
    
    print("\n" + "="*70)
    print("CONGESTION CONTROL TEST - Dynamic Window Demonstration")
    print("="*70)
    print("  - Slow Start (exponential growth from cwnd=1)")
    print("  - Congestion Avoidance (AIMD)")
    print("  - Dynamic window adaptation")
    print("="*70 + "\n")
    
    # Test 1: Large transfer to show full window growth
    print("\n" + "="*70)
    print("TEST 1: Large Transfer (500 bytes) - Full Slow Start Demonstration")
    print("="*70)
    print("Expected: Window grows from 11 bytes > 88+ bytes (slow start)")
    print("-"*70 + "\n")
    
    # Start server on Node 2, Port 80
    s.cmdTestServer(2, 80)
    s.runTime(5)
    
    # Start client on Node 1, transfer 500 bytes
    s.cmdTestClient(1, 2, 41, 80, 500)
    
    # Run for sufficient time to complete large transfer
    s.runTime(120)
    
    # Close connection
    s.cmdClientClose(1, 2, 41, 80)
    s.runTime(5)
    
    print("\n" + "="*70)
    print("TEST 1 COMPLETE")
    print("="*70 + "\n")
    
    # Test 2: Medium transfer to show transition to congestion avoidance
    print("\n" + "="*70)
    print("TEST 2: Medium Transfer (200 bytes) - Reaching ssthresh")
    print("="*70)
    print("Expected: Window reaches ssthresh, switches to additive increase")
    print("-"*70 + "\n")
    
    # Start new server on Node 3, Port 81
    s.cmdTestServer(3, 81)
    s.runTime(5)
    
    # Start client on Node 1, transfer 200 bytes
    s.cmdTestClient(1, 3, 42, 81, 200)
    
    # Run transfer
    s.runTime(80)
    
    # Close connection
    s.cmdClientClose(1, 3, 42, 81)
    s.runTime(5)
    
    print("\n" + "="*70)
    print("TEST 2 COMPLETE")
    print("="*70 + "\n")
    
    # Test 3: Short transfer to show initial slow start
    print("\n" + "="*70)
    print("TEST 3: Short Transfer (50 bytes) - Initial Slow Start Only")
    print("="*70)
    print("Expected: Window grows from 11 > 22 > 44 bytes")
    print("-"*70 + "\n")
    
    # Start server on Node 5, Port 82
    s.cmdTestServer(5, 82)
    s.runTime(5)
    
    # Start client on Node 2, transfer 50 bytes (2 and 5 are directly connected)
    s.cmdTestClient(2, 5, 43, 82, 50)
    
    # Run transfer
    s.runTime(60)
    
    # Close connection
    s.cmdClientClose(2, 5, 43, 82)
    s.runTime(5)
    
    print("\n" + "="*70)
    print("TEST 3 COMPLETE")
    print("="*70 + "\n")
    
    print("\n" + "="*70)
    print("ALL TESTS COMPLETE")
    print("="*70)
    print("TEST 1: Full slow start with large transfer")
    print("TEST 2: Transition from slow start to congestion avoidance")
    print("TEST 3: Early slow start phase with small transfer")
    print("cwnd growth (slow start: 1>2>4>8)")
    print("ssthresh transitions")
    print("AIMD behavior after reaching ssthresh")
    print("="*70 + "\n")

if __name__ == '__main__':
    main()
