# Sources/CalloutPlacementModule

- CalloutPlacement: where the callout of a moment picked on a chart stands over its plot, flush with the edge of the half the moment isn't in, as wide as 0.6 of the plot (plotShare) or the widest given, whichever is less, so it keeps its width and place while the finger moves within a half;
- isCompact(plotWidth:maxWidth:), whether that width is under the widest, and spanning(_:), across the whole plot (pure, no IO; HistoryFeature's callout, its tests on the Mac)
