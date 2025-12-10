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

    # Add only TCP-related channels
    s.addChannel(s.TRANSPORT_CHANNEL);
    s.addChannel("Project3TGen");

    # Let network initialize (routing happens automatically in background)
    s.runTime(300);
    
    # Start server on Node 1, Port 80
    s.cmdTestServer(1, 80);
    s.runTime(60);

    # Start client on Node 2, connecting to Node 1:80, transfer 100 bytes
    s.cmdTestClient(2, 1, 41, 80, 100);
    s.runTime(1);
    s.runTime(1000);



if __name__ == '__main__':
    main()
