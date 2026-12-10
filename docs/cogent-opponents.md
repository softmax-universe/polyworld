# League opponents

In a Light vs Dark client built with `-d:cogent`, the policies entered in the
Softmax league can be downloaded and put on the bot seats of a match. The
player's cogent downloads them with an actuator, or the player does from the
chat panel. [cogents.md](cogents.md) covers the connection and the panel, and
[cogent-replays.md](cogent-replays.md) the other actuators; the result, error
and event rules there ("How it works") hold here too.

The cogent reads the same contract in its client guide,
[`games/light_vs_dark/cogentguide.md`](../games/light_vs_dark/cogentguide.md).
When you change one, change the guide, its registration in `cogentchat.nim`,
this page and `test_cogent_opponents.nim` together.

## For the player

1. Open the chat panel (`F9`) while signed in.
2. `/opponents` lists who is in the league, numbered.
3. `/download 3` fetches number 3 of that list. The panel says when it is
   done, or why it could not be.
4. In **Single Player**, click a seat. The downloaded policy is under
   **Bot policy**, named `<player>: <policy> v<version>`. **Add bot** seats it.
   A multiplayer room's seats offer the same list.

Or ask the cogent to do steps 2 and 3.

**Softmax hands a policy's source only to its owner and to Softmax team
members.** An ordinary account can download its own policies and no one
else's; the download then fails and says so. A team member's account can
download any policy.

## Actuators and the sensor

| Name | Kind | Arguments | Result or value | Events that follow |
| --- | --- | --- | --- | --- |
| `opponent_find` | actuator | none | `league` | `opponent_found` |
| `opponent_download` | actuator | `policy_versions` (list of policy version ids, at most 50); `force` | `queued`, `already_downloaded` | `opponent_downloaded` for each, `opponent_downloads_finished` |
| `opponents` | sensor, pulled | none | `opponents` (at most 200), `total` | none |
| `league_entrants` | sensor, pulled | none | `league`, and `found`: the last `opponent_found` event with its `tag`, once a listing has ended | none |

`opponent_find` is an actuator though it changes nothing the player sees: it
starts a request to Softmax, and the entrants arrive later in an event. A
cogent's agents cannot subscribe to events (only a policy on its machine
can), so `league_entrants` gives them the same listing with a pull.

## Events

| `kind` | When | Extra fields |
| --- | --- | --- |
| `opponent_found` | Softmax answered with the league's entrants | `ok`, `league`, `entrants` or `error` |
| `opponent_downloaded` | One policy's download ended | `policy_version`, `ok`, `opponent` or `error` |
| `opponent_downloads_finished` | Nothing is left to fetch | `downloaded`, `failed` |

An entrant has `policy_version`, `policy`, `version`, `label`, `player`,
`owner`, `champion` and `downloaded`. A downloaded opponent has those and
`name`, `bytes`, `playable`, and `problem` when this build cannot run it.

The events are also sent, without a `tag`, when the player uses `/opponents`
and `/download`. Like the replay events, each carries `playback`.

## What the client asks Softmax

All with the player's credential, at the API in `SOFTMAX_API_URL`:

| Step | Request |
| --- | --- |
| List the league | `GET /v2/league-policy-memberships?league_id=<league>&active_only=true&limit=200` |
| Name a policy that was not listed | `GET /stats/policy-versions/<id>` |
| Get a download link, as the owner | `GET /v2/policy-files/<id>/download` |
| Get a download link, as a team member | `GET /v2/policy-files/download?policy_ref=<id>` with `X-Use-Elevated-Privileges: true` |
| Fetch the file | `GET` the `download_url` of the answer, with no credential |

The team-member request is made only after the owner's is refused with 403 or
404. Softmax answers it 403 for an account that is not a team member. The
league is the one in `cogentchat.nim` (`League`). At most two downloads run at
once, and the listing is the first 200 entrants.

## What is kept

A downloaded opponent is two files in `Polyworld/Light vs Dark/Opponents` in
the user's application data folder, beside the replay library, named by the
policy version id:

- `<id>.bas`: the BASIC source. An uploaded policy may be a ZIP of one `.bas`
  and resource files; only the source is kept, because a local match gives a
  bot no resource files.
- `<id>.json`: the names Softmax gave, the size, and `problem`.

When it is stored, the policy is compiled and played for two seconds in a
scratch match, as a cogent's own policy is (`checkPolicy`). One that fails is
kept and listed with `playable: false`, and is not offered in the setup.
Delete the two files to remove an opponent.

The policies the player's own cogent sends with `submit_policy` are kept in
the same folder and offered in the same list, as `Cogent: <name> v<version>`
([cogents.md](cogents.md), "The cogent's policies"). Their files are
`cogent-<the name's bytes in hex>.bas` and `.json`. A policy version id is at
most 80 letters, digits, `-` and `_` and may not start with `cogent-`
(`safeId`), so a download cannot write a cogent's file and a cogent's policy
cannot write a download's. They are not league opponents: `opponents`,
`opponent_find` and `opponent_download` do not list or touch them, and the
sensor `policies` lists them instead.

## Where the code is

| File | Role |
| --- | --- |
| `games/light_vs_dark/cogentopponents.nim` | Answers each action, runs the listing and the downloads, reads the opponents folder, and stores the cogent's own policies there. |
| `games/light_vs_dark/cogentchat.nim` | Registers the actuators and the sensor (`registerReplays`), hands their arguments to `actOnOpponents`, runs `/opponents` and `/download`, and shows the notices. |
| `games/light_vs_dark/frontend.nim` | `readOpponents` adds the playable opponents, and the cogent's stored policies, to the setup's bot list when the folder changes. |
| `src/polyworld/softmaxaccounts.nim` | `SoftmaxHttp.start` fetches a whole address and can ask with `elevated`. |

## Checks

```sh
nim r games/light_vs_dark/tests/test_cogent_opponents.nim           # in the LvD suite: the folder, the cogent's stored policies
nim r -d:cogent games/light_vs_dark/tests/test_cogent_opponents.nim # adds listing and downloads
```

The end-to-end check in [cogent-replays.md](cogent-replays.md) lists the
league and downloads two policies, one through each download route.

## Limits

- **Only the listing is checked against Softmax itself over AIDE 2.** A
  hosted cogent used `opponent_find` and read 114 entrants from
  `league_entrants` (2026-12-07). Downloads worked against softmax.com with
  the AIDE 1 client (27 policies, 2026-12-03 and 12-04, on a team member's
  account). The code that asks Softmax did not change in the move to AIDE 2,
  but downloads have not been run against softmax.com since.
- **Other people's policies need a team member's account.** Letting every
  player download them needs a change on the platform.
- **The setup's bot list was not checked on screen.** The opponents reach the
  list the bundled bots are in; a downloaded opponent was played in a headless
  match.
- **The cogent cannot start a match.** The player picks the opponent.
- **A policy that needs its resource files will not run.**
