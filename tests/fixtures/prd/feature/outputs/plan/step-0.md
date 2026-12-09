### Step 0: Pre-check

- [ ] backend: the `redis` queue connection is configured (`QUEUE_CONNECTION=redis` in `.env.testing`).
- [ ] backend: `php artisan migrate:status` shows no pending migrations on the base branch.
- [ ] frontend: `npm ci` succeeds and `npm test -- --run` is green on the base branch.
