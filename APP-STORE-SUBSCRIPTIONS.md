# HolySteps Apple subscription ladder

New purchases use fourteen auto-renewable products in the existing **HolySteps Complete** subscription group. Apple
permits only one active subscription in a group, so a customer can move between these plans without starting an
overlapping HolySteps renewal.

Levels, highest service first:

1. `com.holysteps.app.unified.family.yearly`
2. `com.holysteps.app.unified.couple.yearly`
3. `com.holysteps.app.complete.monthly` and `com.holysteps.app.complete.yearly`
4. `com.holysteps.app.choose2.monthly` and `com.holysteps.app.choose2.yearly`
5. The monthly and yearly `com.holysteps.app.unified.calm`, `unified.fitness`, `unified.cycle` and
   `unified.wellness` products.

## Safe migration order

1. Run **Create canonical subscriptions** with `apply=no`.
2. After the preflight identifies HolySteps Complete as the target and lists only the expected products, rerun it
   with `apply=yes`.
3. Run **Configure subscription group** with `apply=no`, then `apply=yes` to write levels and public English/Spanish
   localizations.
4. Set and audit prices, then run the status and catalog audits again.
5. Only after validation should the release owner change sale availability or submit subscriptions for review.

The scripts never delete, move, hide or submit a product. Apple does not expose an API operation for moving an
existing subscription between groups, so the migration creates replacement product IDs in the canonical group.
Family Sharing is enabled at creation only for Family. It is deliberately not enabled for Couple: Apple Family
Sharing permits up to five additional people and cannot be turned off, which would silently turn the advertised
two-person plan into a six-person plan. Couple must remain unavailable until an exact two-seat delivery flow is
validated; this migration does not change availability or submit it for review.

## Existing subscribers

The ten original split-group IDs (`calm`, `fitness`, `cycle`, `wellness`, `couple` and `family`) remain recognized by
both the iOS app and the server. They are included when StoreKit restores and verifies entitlements, but they are not
offered for a new purchase. The app keeps the actual owned Apple product ID so it can detect a legacy group accurately;
when a legacy subscriber chooses a canonical plan, it opens Apple's subscription manager instead of risking a second
subscription. No legacy product should be removed from entitlement mappings, even after it is no longer sold.
