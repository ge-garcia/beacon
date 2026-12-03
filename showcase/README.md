# Ambient light showcase

The showcase reads a Linux Industrial I/O ambient light sensor every 500 ms. It
then publishes lux readings on the typed `AmbientLight` topic. An in-process
Reliable subscriber prints each published reading with the `AmbientLight:`
prefix.

## Run

1. Build the showcase from this directory:

   ```sh
   alr -n build
   ```

2. Run the sensor:

   ```sh
   ./bin/ambient_light_sensor
   ```

The default device directory is `/sys/bus/iio/devices/iio:device0`.
Pass one positional argument to use another device directory or a test fixture:

```sh
./bin/ambient_light_sensor /path/to/device
```

Stop the program with Ctrl+C.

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

The showcase uses one task and no UDP transport.
