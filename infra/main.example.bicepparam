// Copy to main.local.bicepparam and fill in your values.
// main.local.bicepparam is git-ignored, so your email is not committed.
using './main.bicep'

param alertEmail = 'you@example.com'
// Free Trial subscriptions are often blocked from SQL or App Service in some regions.
// swedencentral worked for this project; if a deploy fails with a quota/region error, try another.
param location = 'swedencentral'
