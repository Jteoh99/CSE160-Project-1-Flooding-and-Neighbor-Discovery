#!/usr/bin/env python
"""
Project 3 - TCP Transport Layer Test Script
Tests connection setup, teardown, and data transfer
"""

from TestSim import TestSim

def main():
    # Create simulation
    s = TestSim()
    
    # Initialize network
    print("\nInitializing Network")
    s.runTime(1)
    s.loadTopo("long_line.topo")
    s.loadNoise("no_noise.txt")
    s.bootAll()
    
    # Add debug channels
    s.addChannel(s.COMMAND_CHANNEL)
    s.addChannel(s.GENERAL_CHANNEL)
    s.addChannel(s.TRANSPORT_CHANNEL)
    s.addChannel(s.ROUTING_CHANNEL)
    
    # Let network stabilize
    print("\nNetwork Stabilization (30 seconds)")
    s.runTime(30)
    
    # Test 1: Simple Server-Client Connection
    print("\nTEST 1: Simple TCP Connection")
    print("Starting server on Node 1, Port 80")
    s.cmdTestServer(1, 80)
    s.runTime(2)
    
    print("Starting client on Node 5, connecting to Node 1:80")
    s.cmdTestClient(5, 88, 80, 50)
    s.runTime(20)
    
    # Test 2: Multiple hops connection
    print("\nTEST 2: Multi-hop TCP Connection")
    print("Starting server on Node 10, Port 80")
    s.cmdTestServer(10, 80)
    s.runTime(2)
    
    print("Starting client on Node 15, connecting to Node 10:80")
    s.cmdTestClient(15, 88, 80, 100)
    s.runTime(30)
    
    print("\nTests Complete")

if __name__ == '__main__':
    main()
