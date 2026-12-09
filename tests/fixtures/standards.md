## Project Coding Standards

- **No raw SQL.** All queries go through Eloquent models and scopes. String-concatenated SQL is
  never acceptable.
- **Every API route is authenticated.** Routes live inside the `auth:api` middleware group;
  authorization (role/ownership) is checked explicitly in the controller or a policy.
- **Tenant scoping** always goes through the model's existing scope (e.g. `Note::forTeam()`), never
  an ad-hoc `where()`.
- **Tests** — every new endpoint has a feature test covering the happy path and the denial path.
- **Controllers stay thin**; non-trivial logic belongs in a service class.
