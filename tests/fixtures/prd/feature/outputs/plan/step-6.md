### Step 6: Invite token endpoint

**Repo:** backend
**Depends on:** ST-1
**Delivers:** S-3.AC-1, S-3.AC-2
**Implements:** API-3
**Consumes:** none
**Size:** S
**Flags:** None
**Not in this step:** `routes/api.php` is also edited by ST-2 and ST-3
**Commit message:** feat(invites): invite token endpoint

#### Distilled Context
- (see step-2.md for a full example)

#### Tasks
- [ ] Invite token endpoint

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Http/Controllers/Api/InviteTokenController.php` | modify | - |
| `routes/api.php` | modify | - |

#### Tests & Verification
- run the repo's test command

#### Hand-off
- Invite token endpoint is in place.
