# Sources/PressureHistogramModule

- PressureHistogram: how often one source's readings stood in each pressure range, superseded readings left out, thinned to one an hour (weather) or a minute (barometer), in the person's unit;
- ranges(atMost:), the buckets joined into at most a given number of PressureRanges of one width, 1, 2 or 5 times a power of ten buckets, which the history's histogram draws (pure, no IO)
