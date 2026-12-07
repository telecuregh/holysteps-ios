# HolySteps Apple subscription ladder

All fourteen auto-renewable products belong in one subscription group. Apple permits only one active subscription in a
group, so this prevents overlapping HolySteps billing and gives each Apple ID one HolySteps renewal.

Levels, highest service first:

1. Family yearly
2. Couple yearly
3. Complete monthly and Complete yearly
4. Choose 2 monthly and Choose 2 yearly
5. Faith/Calm, Fitness, Women's Health and Men's Health, monthly and yearly

Run **Configure subscription group** in GitHub Actions first with `apply=no`. If the audit confirms one group, rerun
with `apply=yes`; it writes the levels and the English/Spanish Choose 2, Women's Health and Men's Health subscription
names. If the audit finds
multiple groups, it deliberately writes nothing: existing Apple product IDs cannot be moved by this repository's API
automation, so reconcile the products in App Store Connect or with Apple Developer Support, then rerun the workflow.

The app independently compares StoreKit `subscriptionGroupID` values before any subscription change. Until this
catalog audit passes, it blocks a second purchase and opens Apple's subscription manager instead.
