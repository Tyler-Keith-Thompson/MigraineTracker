# Sources/MedicationEventsDrawer

- MedicationEventsPlugin: the debug drawer's Medication events entry, every StoredMedicationDose the Health store returns for the last 3 days (HealthStore.medicationDoses(in:), before the service filters them), earliest first, each titled by the first 8 hex characters of its HealthKit sample's identifier (StoredMedicationDose.sampleIdentifier, "Event 1A2B3C4D"), with its log status and schedule type in HealthKit's case names, its start, end and scheduled times to the second (ISO 8601), and its medication as "Medication A", "Medication B" in order of first appearance, never its name or identifier;
- read on Refresh through a MedicationEventsModel whose read outlives the drawer;
- linked into debug builds only (iOS)
