# Verify inputs — ratified deviations & out-of-scope

## Intentional deviations (do NOT flag)
- The CSV is built in the controller rather than a dedicated service class — accepted for this
  single-endpoint feature; a service will be introduced when a second export lands.

## Out of scope (do NOT flag)
- Pagination / streaming for very large exports.
- PDF export and scheduled exports.
