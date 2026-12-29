# Sources/WatchMovement

- How much the watch moves, by the hour: MovementHour (a whole UTC hour's start, the seconds recorded, the mean movement in thousandths of a g (ENMO, the mean of how far the acceleration's size passes 1 g), the minutes still (the size's standard deviation under 13 mg) and isWorn, false when every recorded minute is still, as on a charger);
- MovementAccumulator, which works one out sample by sample, holding a mean and a spread a minute, a sample that isn't finite or outside the hour passed over;
- a @Mockable package MovementSensor over CMSensorRecorder (watchOS alone, unavailable elsewhere, its reads on a dispatch queue of its own, each adding the samples of a few minutes to the MovementAccumulator it is given);
- ReceivedMovementHour, an hour and when it arrived on the iPhone;
- a @Mockable MovementHourStore (Container.movementHourStore, .cached, in memory under a key of its own; Container.movementHourFileStore(url), the iPhone app's, one file, each hour sealed alone, with when it arrived, under the data key, bound to the label "MovementHour", written whole and atomically, complete until first unlock, out of backups) that keeps each hour once (the one with more seconds recorded, from when that one arrived), for 400 days by Container.migraineLogClock, and reads them by span, a read never giving one past its 400 days and writing the file back without it (a write that fails doesn't fail the read, and the next one tries again), its revision advancing as each keep ends, failed or not, and never for a read;
- the first hour makes the key as .background, and while none can be had the hours wait in memory, read back with the rest;
- an empty store makes no key;
- an hour under a key not held is passed over and a damaged file started again;
- MovementHourStoreError (cannotRead, cannotSave, dataKeyUnavailable);
- never synced
