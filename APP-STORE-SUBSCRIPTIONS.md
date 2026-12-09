# HolySteps Apple subscription ladder

New purchases use twelve auto-renewable products in the existing **HolySteps Complete** subscription group. Apple
permits only one active subscription in a group, so a customer can move between these plans without starting an
overlapping HolySteps renewal.

Levels, highest service first:

1. `com.holysteps.app.unified.family.yearly`
2. `com.holysteps.app.unified.couple.yearly`
3. `com.holysteps.app.complete.monthly` and `com.holysteps.app.complete.yearly`
4. (Not for sale) `com.holysteps.app.choose2.monthly` and `com.holysteps.app.choose2.yearly`: Choose 2 is not an
   approved plan. The app hides it (`StoreKitManager.chooseTwoForSale = false`), the scripts skip it and
   `set_sub_prices.py` refuses a price for it unless `CHOOSE_TWO_FOR_SALE=yes` is set by the owner.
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
two-person plan into a six-person plan. Couple covers Faith, Cycle and Wellness for two people; Family covers all
four plans. Couple must remain unavailable until an exact two-seat delivery flow is
validated; this migration does not change availability or submit it for review.

## Existing subscribers

The ten original split-group IDs (`calm`, `fitness`, `cycle`, `wellness`, `couple` and `family`) remain recognized by
both the iOS app and the server. They are included when StoreKit restores and verifies entitlements, but they are not
offered for a new purchase. The app keeps the actual owned Apple product ID so it can detect a legacy group accurately;
when a legacy subscriber chooses a canonical plan, it opens Apple's subscription manager instead of risking a second
subscription. No legacy product should be removed from entitlement mappings, even after it is no longer sold.

## Prices

The owner's US prices (the app's built-in prices and `set_sub_prices.py` check the same table): Faith (calm) 6.99/mo
and 49.99/yr, Fitness 7.99 and 59.99, Cycle 6.99 and 29.99, Wellness 6.99 and 49.99, Complete 14.99 and 99.99,
Couple 149.99/yr, Family 179.99/yr.
