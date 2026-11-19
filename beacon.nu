# Beacon build, test, proof, and demo runner
def beacon [] {
    help beacon
}

# Build library (with network or --no-net for in-process only)
def "beacon build" [--no-net] {
    print $"(ansi green_bold)==> Building library \(no-net: ($no_net)\)...(ansi reset)"
    if $no_net {
        with-env { BEACON_NETWORK: "no" } { alr build }
    } else {
        alr build
    }
}

# Build and run all unit tests (or loop continuously with --loop)
def "beacon test" [--loop, --sleep: duration = 1sec] {
    do {
        cd tests
        print $"(ansi green_bold)==> Building tests...(ansi reset)"
        alr build

        let binaries = [
            ./bin/bridge_tests
            ./bin/bridge_startup_tests
            ./bin/bridge_shutdown_tests
            ./bin/bridge_receive_shutdown_tests
            ./bin/bridge_ingress_tests
            ./bin/queue_tests
            ./bin/topic_tests
            ./bin/topic_load_tests
            ./bin/wire_tests
            ./bin/transport_tests
        ]

        let run_suite = {||
            $binaries | each {|bin|
                if ($bin | path exists) {
                    print $"(ansi cyan)--> Running ($bin)(ansi reset)"
                    ^$bin
                    if $env.LAST_EXIT_CODE != 0 {
                        error make { msg: $"Test failed: ($bin)" }
                    }
                }
            }
        }

        if $loop {
            loop {
                do $run_suite
                sleep $sleep
                print ""
            }
        } else {
            do $run_suite
        }
    }
}

# Build Raspberry Pi Pico (RP2040) firmware
def "beacon board" [] {
    do {
        cd board
        print $"(ansi green_bold)==> Building RP2040 board target...(ansi reset)"
        alr build
    }
}

# Run SPARK flow analysis and formal proof
def "beacon prove" [] {
    do {
        cd prove
        print $"(ansi green_bold)==> Running SPARK flow analysis...(ansi reset)"
        alr exec -- gnatprove -P ../beacon.gpr --mode=flow

        print $"(ansi green_bold)==> Running SPARK proof of Beacon.Queue...(ansi reset)"
        alr exec -- gnatprove -P beacon_prove.gpr
    }
}

# Run in-process demo
def "beacon demo-inproc" [] {
    do {
        cd demo
        print $"(ansi green_bold)==> Building and running in-process demo...(ansi reset)"
        alr build
        ./bin/inproc_demo
    }
}

# Run multicast subscriber + publisher demo in a single terminal
def "beacon demo-net" [
    group: string = "239.255.0.1"
    port: int = 5000
    count: int = 5
    interval_ms: int = 1000
] {
    do {
        cd demo
        print $"(ansi green_bold)==> Building network demo...(ansi reset)"
        alr build

        print $"(ansi cyan)--> Starting subscriber & publisher on ($group):($port)...(ansi reset)"
        # Run subscriber in background and stream output while publisher sends
        ^./bin/net_subscriber $group ($port | into string) ($count | into string) &
        sleep 250ms
        ^./bin/net_publisher $group ($port | into string) ($interval_ms | into string)
    }
}

# Run the entire showcase pipeline sequentially
def "beacon all" [] {
    beacon build
    beacon build --no-net
    beacon test
    beacon board
    beacon prove
    beacon demo-inproc
    beacon demo-net
    print $"(ansi green_bold)==> All Beacon checks, proofs, and builds succeeded!(ansi reset)"
}
