### Step 3: Send endpoint, event and queued email

**Repo:** backend
**Depends on:** ST-1
**Delivers:** S-2.AC-1, S-2.AC-2, S-2.AC-3
**Implements:** API-2, EV-1
**Consumes:** none
**Size:** S
**Flags:** None
**Not in this step:** `routes/api.php` is also edited by ST-2 and ST-6; `app/Http/Controllers/Api/CandidateInviteController.php` is also edited by ST-2
**Commit message:** feat(invites): send endpoint, event and queued email

#### Distilled Context
- (see step-2.md for a full example)

#### Tasks
- [ ] Send endpoint, event and queued email

#### Files to Create / Modify
| File | Action | Key details |
|------|--------|-------------|
| `app/Http/Controllers/Api/CandidateInviteController.php` | modify | - |
| `routes/api.php` | modify | - |
| `app/Http/Requests/SendInvitesRequest.php` | modify | - |
| `app/Events/InviteCreated.php` | modify | - |
| `app/Mail/CandidateInviteMail.php` | modify | - |

#### Tests & Verification
- run the repo's test command

#### Hand-off
- Send endpoint, event and queued email is in place.
