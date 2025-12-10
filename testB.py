from TestSim import TestSim

def main():
    # Get simulation ready to run.
    s = TestSim();

    # Before we do anything, lets simulate the network off.
    s.runTime(1);

    # Load the the layout of the network.
    s.loadTopo("pizza.topo");

    # Add a noise model to all of the motes.
    s.loadNoise("meyer-heavy.txt");

    # Turn on all of the sensors.
    s.bootAll();

    # Add the main channels. These channels are declared in includes/channels.h
    s.addChannel(s.COMMAND_CHANNEL);
    s.addChannel(s.GENERAL_CHANNEL);
    s.addChannel(s.TRANSPORT_CHANNEL);
    
    # Add Project 3 debug channel
    s.addChannel("Project3TGen");

    # Let network initialize and discover neighbors
    s.runTime(100);
    
    # Trigger neighbor discovery on all nodes
    for i in range(1, 21):  # pizza.topo has 20 nodes
        s.neighborDMP(i);
    
    # Wait for neighbor discovery to complete
    s.runTime(100);
    
    # Trigger route discovery (link-state routing)
    for i in range(1, 21):
        s.routeDMP(i);
    
    # Wait for routing tables to converge
    s.runTime(100);
    
    # Routes have converged
    
    # Start server on Node 1, Port 80
    s.cmdTestServer(1, 80);
    s.runTime(60);

    # Start client on Node 13, connecting to Node 1:80, transfer 100 bytes
    s.cmdTestClient(13, 1, 41, 80, 100);
    s.runTime(1);
    s.runTime(1000);



if __name__ == '__main__':
    main()
