# Projects

A project is a place for one thing you work on: a name, instructions, files, and as many chats as you like. Every chat
of the project can draw on its files, today or in a month, on each of your devices.

Your server keeps the projects. OpenClient shows them when the server has a [projects API](#what-a-server-offers), and
there is nothing to turn on in the app. LiteLLM and Ollama do not have one by themselves.

## Using a Project

1. **Create it** with **+** beside **Projects**, above the folders of your chats. Its instructions tell all of its chats
   how to answer.
2. **Add files** at the top of the project, by dropping them, or in one of its chats with **Add Files to Project**. A
   file goes up whole, whatever it is. The list says when its text can be searched, and gives the server's reason when
   it cannot be read.
3. **Chat.** The model knows which files there are and looks into them when a question needs it. Below the answer you
   see which files it drew on, and open them from there.

Good to know:

- Models with function calling search and read the files by themselves. For other models, OpenClient searches with your
  question and sends the best passages along.
- A picture that you attach to a message goes into the message, where the model sees it. Add it in **Project Files** to
  keep it in the project.
- In a chat outside a project, a file goes into the one message that you attach it to, and is not kept.
- A chat joins a project when you move it there, as it would join a folder.
- A new version of a file is another file. Delete the old one when you do not need it.
- The projects, their instructions and their files are on your server. The chats are on your devices, and in iCloud if
  you sync them.
- Deleting a project deletes its files from the server, for all your devices. The chats stay, in a folder with its name.
- A private chat has no project. An on-device model reaches the files only in a chat where you allow server tools.

## What a Server Offers

The API is at `/v1/projects` of the server address in **Settings**, and takes the same API key and custom headers as
chats. It can be a program of its own, behind a reverse proxy that passes everything else on to LiteLLM or Ollama.

| Request | Body | Answer |
|---|---|---|
| `GET /v1/projects` | | `{"data": [project], "limits": {"file_bytes": 33554432, "instructions": 16000}}` |
| `POST /v1/projects` | `{"id", "name", "instructions"}` | The project. The app chooses the ID, so a repeated request makes no second one |
| `PATCH /v1/projects/{project}` | `{"name", "instructions"}`, or one of them | The project |
| `DELETE /v1/projects/{project}` | | Any `2xx` |
| `GET /v1/projects/{project}/files` | | `{"data": [file]}`, the newest first |
| `POST /v1/projects/{project}/files?name=Offer.pdf` | The bytes of the file | The file, as soon as it is stored |
| `DELETE /v1/projects/{project}/files/{file}` | | Any `2xx` |
| `GET /v1/projects/{project}/files/{file}/content` | | The bytes of the file |
| `GET /v1/projects/{project}/files/{file}/text?from=0` | | `{"name", "pieces", "from", "next", "text"}` |
| `POST /v1/projects/{project}/search` | `{"query"}`, and the name of one file in `"file"` | `{"results": [passage], "being_read": ["Offer.pdf"]}` |

A project, a file and a passage:

```json
{
  "id": "5f0c1a52-6f0e-4d57-9d0b-3f1f8f0c2a11", "name": "Kitchen", "instructions": "Answer in metric units.",
  "created": "2026-12-01T09:30:00Z", "updated": "2026-12-01T09:30:00Z", "files": 1
}
```

```json
{
  "id": "0b8c7d1e-1f3a-4c55-8a39-6f2f2b7c9d20", "name": "Offer.pdf", "size": 481223,
  "uploaded": "2026-12-01T09:31:00Z", "state": "ready", "pieces": 12, "vectors": 12, "vectors_due": 0
}
```

```json
{
  "file": "0b8c7d1e-1f3a-4c55-8a39-6f2f2b7c9d20", "name": "Offer.pdf", "title": "Offer 1182",
  "section": "Terms", "text": "The offer stands for 30 days.", "piece": 4
}
```

- IDs are UUIDs in small letters. Dates are in ISO 8601, in whole seconds.
- The server takes the text out of a file and cuts it into pieces, counted from 0. `text` gives as many of them as fit
  into one answer, and `next` is the piece to go on from. It is missing at the end.
- `state` is `waiting`, `reading`, `ready` or `refused`, with the `reason` for a refusal. `vectors` counts the pieces
  that are also found by their meaning, and `vectors_due` those that will be. `near_copy_of` may name an earlier file
  with nearly the same text. `title` and `section` may be missing.
- `search` gives the best passage first. `being_read` names the files that it did not cover yet.
- An error is `{"error": {"message": "…", "code": "…"}}` with a `4xx` status, and the app shows its message. When the
  text of a file is asked for that is still being read, answer `409` with the code `being_read`.
- A `403`, `404`, `405` or `501` for the list tells the app that there are no projects, or none for this key.
