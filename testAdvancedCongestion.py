from TestSim import TestSim

def main():
    # Create simulation
    s = TestSim()
    
    # Load simple topology for focused testing
    s.loadTopo("congestion_test.topo")
    
    # Load noise model
    s.loadNoise("no_noise.txt")
    
    # Enable all debug channels
    s.addChannel("Project3TGen")
    s.addChannel("Transport")
    
    # Boot all nodes
    s.bootAll()
    
    # Wait for boot
    s.runTime(10)
    
    # Initialize neighbor discovery for all 7 nodes
    for i in range(1, 8):
        s.neighborDMP(i)
    
    s.runTime(50)
    
    # Initialize routing for all 7 nodes
    for i in range(1, 8):
        s.routeDMP(i)
    
    s.runTime(100)
    
    print("\n" + "="*70)
    print("ADVANCED CONGESTION CONTROL TEST")
    print("="*70)
    print("Testing dynamic window with various transfer sizes")
    print("="*70 + "\n")
    
    # Test Case 1: Very large transfer to push window to maximum
    print("\nTEST CASE 1: Very Large Transfer (1000 bytes)")
    
    s.cmdTestServer(7, 80)
    s.runTime(5)
    
    s.cmdTestClient(1, 7, 41, 80, 1000)
    s.runTime(180)
    
    s.cmdClientClose(1, 7, 41, 80)
    s.runTime(5)
    
    print("\n>>> TEST CASE 1 COMPLETE\n")
    print("-"*70 + "\n")
    
    # Test Case 2: Multiple small transfers
    print("\n>>> TEST CASE 2: Sequential Small Transfers (3 * 80 bytes)")
    print("    Goal: Show window reset and regrowth for each connection")
    print("    Expected: Each connection starts with cwnd=1, grows independently\n")
    
    s.cmdTestServer(5, 81)
    s.runTime(5)
    
    # Transfer 1
    print("  Transfer 1/3...")
    s.cmdTestClient(2, 5, 42, 81, 80)
    s.runTime(50)
    s.cmdClientClose(2, 5, 42, 81)
    s.runTime(5)
    
    # Transfer 2
    print("  Transfer 2/3...")
    s.cmdTestClient(2, 5, 43, 81, 80)
    s.runTime(50)
    s.cmdClientClose(2, 5, 43, 81)
    s.runTime(5)
    
    # Transfer 3
    print("  Transfer 3/3...")
    s.cmdTestClient(2, 5, 44, 81, 80)
    s.runTime(50)
    s.cmdClientClose(2, 5, 44, 81)
    s.runTime(5)
    
    print("\n>>> TEST CASE 2 COMPLETE\n")
    print("-"*70 + "\n")
    
    # Test Case 3: Gradual growth demonstration
    print("\n>>> TEST CASE 3: Progressive Transfer Sizes")
    print("    Goal: Show how window adapts to different data volumes")
    print("    Transfers: 30, 100, 300 bytes\n")
    
    s.cmdTestServer(6, 82)
    s.runTime(5)
    
    # Small
    print("  Small transfer (30 bytes)...")
    s.cmdTestClient(3, 6, 45, 82, 30)
    s.runTime(40)
    s.cmdClientClose(3, 6, 45, 82)
    s.runTime(5)
    
    # Medium
    print("  Medium transfer (100 bytes)...")
    s.cmdTestClient(3, 6, 46, 82, 100)
    s.runTime(60)
    s.cmdClientClose(3, 6, 46, 82)
    s.runTime(5)
    
    # Large
    print("  Large transfer (300 bytes)...")
    s.cmdTestClient(3, 6, 47, 82, 300)
    s.runTime(90)
    s.cmdClientClose(3, 6, 47, 82)
    s.runTime(5)
    
    print("\n>>> TEST CASE 3 COMPLETE\n")
    print("-"*70 + "\n")
    
    print("\n" + "="*70)
    print("ALL ADVANCED TESTS COMPLETE")
    print("="*70)
    print("  1. [CONGESTION] SLOW START messages with cwnd doubling")
    print("  2. [CONGESTION] AIMD INCREASE messages (additive increase)")
    print("  3. [WINDOW] messages showing cwnd and ssthresh values")
    print("  4. Window size in 'Data Packet Sent' messages (window=X/Y)")
    print("  - Slow Start: cwnd doubles per RTT until ssthresh")
    print("  - Congestion Avoidance: cwnd += 1 per RTT (AIMD)")
    print("  - Each connection starts fresh with cwnd=1")
    print("  - Window dynamically adapts to available capacity")
    print("="*70 + "\n")

if __name__ == '__main__':
    main()
