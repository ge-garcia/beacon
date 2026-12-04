# Ambient light showcase

The showcase reads a Linux Industrial I/O ambient light sensor every 500 ms. It
then publishes lux readings on the typed `AmbientLight` topic.
A UDP multicast bridge forwards publications to other processes or devices.
The separate `ambient_light_subscriber` binary prints received readings to
standard output with the `AmbientLight:` prefix.

## Run

1. Build the showcase on each device from this directory:

   ```sh
   alr -n build
   ```

2. Start the subscriber on the receiving device:

   ```sh
   ./bin/ambient_light_subscriber
   ```

3. Start the sensor on the sensor device:

   ```sh
   ./bin/ambient_light_sensor
   ```

The default device directory is `/sys/bus/iio/devices/iio:device0`.
Pass one positional argument to use another device directory or a test fixture:

```sh
./bin/ambient_light_sensor /path/to/device
```

Stop each program with Ctrl+C.

## Graph

`ambient_light_graph.py` plots the readings that the subscriber prints.
The script runs with [uv](https://docs.astral.sh/uv/).
On the first run, uv downloads a Python that includes Tk.
On the receiving device, pipe the subscriber output into the script:

```sh
./bin/ambient_light_subscriber | ./ambient_light_graph.py
```

Without uv, run the script with a Python 3 that has Tk 8.6 or later.
On macOS, `/usr/bin/python3` uses Tk 8.5, which draws an empty window.

The graph shows lux against receive time.
The line holds each reading until the next reading, because the sensor publishes only changes.
The slider sets the number of recent readings in the graph, from 2 to 120.
Move the pointer over the graph to show the time and lux of the nearest reading.
Close the window or press Ctrl+C to stop.

## Network settings

Both programs default to multicast group `239.255.0.1` and UDP port `5000`.
The wire topic ID is `3`.

Pass the same group and port to both programs to use another endpoint:

```sh
# Receiving device:
./bin/ambient_light_subscriber 239.255.0.2 5001

# Sensor device:
./bin/ambient_light_sensor /sys/bus/iio/devices/iio:device0 239.255.0.2 5001
```

The group must be an IPv4 multicast address.
The port must be in `1 .. 65535`.
Each receiver must use the same payload format and topic ID.
The payload contains one IEEE 754 binary64 lux value in network byte order.
The receiver rejects negative, nonfinite, or incorrectly sized payloads.

Both local subscriber queues use `Best_Effort`.
The subscriber receives only new publications; it does not request the current reading.
Start the subscriber first to receive the sensor's initial publication.
A later subscriber waits for the next change greater than 3%.

The sensor does not print readings.
The subscriber writes its startup message and errors to standard error.
Only received lux readings go to standard output.

## Readings

The device directory must contain all three numeric files:

- `in_illuminance_raw`
- `in_illuminance_scale`
- `in_illuminance_offset`

Each file must contain one decimal number on one line.
Numbers may have a sign, an exponent, underscores between digits, and surrounding spaces.
The mantissa must start and end with a digit.
Examples include `7`, `-0.5`, and `7e2`.
Each input must fit the finite `Long_Float` range.

The scale must be positive.
The offset may be signed and fractional.
The program calculates `lux = (raw + offset) * scale`.
Lux must fit the finite, nonnegative `Long_Float` range.
Missing, unreadable, or invalid input produces a diagnostic on standard error and a failure exit status.

Calibration and threshold comparisons use exact decimal values through Ada's standard `Big_Reals` package.
The baseline retains the exact value.
Only the published `Reading.Lux` payload is converted to `Long_Float`.
This avoids rounded threshold boundaries without an epsilon or quantization.
The exact arithmetic uses heap storage.

The first reading is published.
Later readings are published only when their difference from the last published value exceeds 3% of that value.
An exact 3% change does not publish.
Suppressed readings do not change the baseline.
A positive reading after a zero baseline publishes.
Repeated zero readings do not publish.

Each program uses a bridge worker task in addition to its main task.
