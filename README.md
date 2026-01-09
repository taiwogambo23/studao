StuDAO is a simple, democratic governance smart contract for student-led projects. Members can register, create proposals, vote, and finalize outcomes with transparent quorum and majority rules. The implementation focuses on clarity and core features, avoiding cross-contract calls and traits.

## Key Features
- Member registry with open or admin-gated enrollment
- Proposal creation with title, description, and budget metadata
- One-member-one-vote with Yes/No choices
- Configurable quorum and pass threshold
- Bounded voting window by block height, explicit finalization step
- Read-only getters for proposals, votes, and governance parameters

## Data Model
- Members: `map principal -> bool` indicating active membership
- Proposals: `map uint -> { proposer, title, desc, budget, start-height, end-height, yes, no, finalized?, executed?, cancelled? }`
- Votes: `map {prop-id, voter} -> bool` stores the voter’s choice
- Global: next proposal id, open-enrollment flag, quorum and threshold percentages

## Lifecycle
1. Register as member (if open enrollment or added by admin)
2. Create proposal (members only)
3. Vote Yes/No during the voting window
4. Finalize to compute outcome once voting ends
5. (Optional) Execute: mark executed when passed (no cross-contract effects)

## Parameters
- `quorum-pct` (0-100)
- `pass-threshold-pct` (0-100)
- `voting-period` (in blocks)

Defaults are sane and can be updated by the contract admin.

## Commands
- Create a new contract: `clarinet contract new studao`
- Check: `clarinet check`

## Development
- Contracts live in `contracts/`
- Documentation lives in `docs/`
- No cross-contract calls or traits are used

## Security Notes
- No token custody or transfers; governance-only logic
- Admin can manage enrollment mode and governance parameters

## License
MIT