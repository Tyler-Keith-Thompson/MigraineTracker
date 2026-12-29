# Sources/Onboarding

- OnboardingPage, each page of the onboarding by a stable identifier (its raw value), in order, firstOnboarding the six the first onboarding held, unseen(given:);
- OnboardingRecord: a @Mockable record over UserDefaults of the pages the person has seen, answered or skipped (seenPages, markSeen(_:), unseenPages), kept as their identifiers under onboardingPagesSeen, one this version doesn't know kept as it was;
- before any is kept, the earlier versions' finished or skipped mark (onboardingFinished) reads as firstOnboarding seen
