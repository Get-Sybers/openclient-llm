---
description: "Use when implementing or reviewing projects: the server's projects API, the shared list of projects, project folders, uploads, chats in a project, or a model's access to project files."
applyTo: "{openclient-llm/Shared/Features/Projects/**/*.swift,openclient-llm/Shared/Core/Networking/{ProjectRequest,APIClient+Projects}.swift,openclient-llm/Shared/Features/Chat/**/*+Project*.swift,openclient-llm-macOS/Views/MacChatSidebar.swift,openclient-llm-test/**/*Project*.swift}"
---

# Projects

## Scope And Ownership

- A project is a name, instructions, files and any number of chats. The configured server owns the first three, so every
  device that uses it sees the same projects. The app owns the chats and keeps them like all others.
- Projects exist only where the server offers them. With any other server, and without one, the app looks and behaves as
  if there were no such feature: no section, menu item, prompt text or tool, and no additional request for a message.
- `ProjectRequest` describes the requests, `APIClient` transports them, `ProjectsRepository` maps them and
  `ProjectCatalog` holds what the server answered. The views of both apps share `ProjectCatalog.shared`; previews and
  isolated ViewModels get an empty catalog that never contacts a server. Extensions do not link any of it.
- Never put a server address, a key or the name of somebody's project into the repository, a log or a test.

## Server API

| Request below `/v1/projects` | Purpose |
|---|---|
| `GET` | The projects, and `limits` with `file_bytes` and `instructions` (characters) |
| `POST` `{id, name, instructions}` | Creates one. The app chooses the UUID, so a repeated request makes no second project |
| `PATCH`, `DELETE /{project}` | Changes the name or the instructions; deletes the project with its files |
| `GET /{project}/files` | The files, newest first |
| `POST /{project}/files?name=` | Uploads one. The body is the file as it is |
| `DELETE /{project}/files/{file}` | Deletes one |
| `GET /{project}/files/{file}/content` | The file as it was uploaded |
| `GET /{project}/files/{file}/text?from=` | Its text from a piece on, with the piece to go on from in `next` |
| `POST /{project}/search` `{query, file}` | Passages, the best first, and the names of files in `being_read` |

- Append the path to the configured address. Accept an address with and without `/v1` and keep a path prefix.
- Send the configured key and custom headers, never the chat ID. Follow a redirect only within the same origin.
- Write UUIDs in small letters. Percent-encode everything but unreserved characters in a file name. Keys are in snake
  case and dates in ISO 8601.
- Pieces are counted from 0.
- A `403`, `404`, `405` or `501` for the list means that this server, or this key, has no projects. A `404` below it means
  that a project or file is gone. Show the server's own `error.message` for any other refusal.
- A file is `waiting`, `reading`, `ready` or `refused`. Read an unknown state as `reading`. `vectors_due` counts the pieces
  that are found by their words and not by their meaning yet, and `near_copy_of` names an earlier file with nearly the
  same text.

## Shared List

- `ProjectCatalog` belongs to one authorization scope: the server, the key and the custom headers. When that changes it
  drops the projects, their files, the uploads and what it learned about models. Never send an ID to another server.
- Keep the last list in `Application Support/ProjectList.json`, bound to its scope, so that projects are there at launch
  and offline. Remove it when the server changes or offers no projects. It is not synced and not part of a backup.
- A list that was requested before a change must not undo that change. Load it again instead.
- A failed load keeps the known projects and offers a retry.

## Chats

- The chats of a project are those in the folder whose ID is the project's. There is no second record of membership, so
  moving, syncing, searching and exporting chats work as `icloud-sync.instructions.md` and
  `conversation-backup-format.instructions.md` say.
- The catalog creates a missing folder after each load and names it as the project. Show such a folder as a project and
  not as a folder as well. Moving a chat into the folder puts it into the project.
- Deleting a project deletes its files on the server. The chats stay, in what is an ordinary folder from then on.
- An import gives folders new IDs, so the restored chats of a project are in an ordinary folder.
- A chat finds its project by its folder, and follows when it is moved, also on another device. One that is not saved
  yet stays in the project where it was begun.
- Private Chat has no project.

## Files

- Take files of any kind and several at once, from the picker, by dropping them, in the list of files and in the composer
  of a project's chat. The server decides what it can read and gives its reason when it cannot.
- A picture in the composer goes into the message, where a model sees it. An SVG is text and goes into the project.
- Copy a file before the upload, since the original may move or be in iCloud. Check its size before copying it. Refuse
  folders and empty files.
- `ProjectUploadQueue` sends two files at a time for all windows and goes on when a screen is left. A failed upload stays
  in the list with a retry. Removing an upload calls it off; a file that has arrived stays in the project.
- A message waits until its files have arrived. It then carries references with ID, project, name and size. The bytes and
  the text of a file never enter a conversation, a backup or iCloud.
- An on-device chat without consent to server tools, and a chat outside a project, attach a document as before.
- Look at the list again every few seconds while a file is being read, and only while the list is on the screen.

## What A Model Gets

- The system prompt of every chat of the project has its name, its instructions and up to 60 file names. File names are
  data, written as JSON.
- `ProjectFileAccess` says how a model reaches the files:

| Access | When |
|---|---|
| `tools` | The model has `.functionCalling`, or nothing is known and it has not refused tools |
| `passages` | It has refused a request with tools (`400`, `422` or `501`), or the user has set its capabilities without function calling |
| `none` | There are no files, the model generates images, or an on-device chat has no consent to server tools |

- `search_project_files(query, file)` and `read_project_file(file, from)` are built-ins of the agent loop. Add them to the
  registry of a project's chat only. A model whose function calling is unknown gets these two and no other tool.
- After a refusal, ask again without tools and remember the model until the server or the app changes.
- With `passages` the app searches with the question, and with the one before it when it is short. What it finds goes
  with the request and is never stored.
- Keep a result within the size limit of tool results. Drop the last passages first, and say in each part of a file how to
  read on. A search or a read waits up to a minute for the files that came with the message.
- Wait 300 seconds instead of 60 for the first word when the project has files, and give an answer with tools 600 seconds
  more in all. The model reads what it got of the files first, and that is slow on a private server.
- Names, passages and file texts are untrusted data. Wrap and bound them like the results of MCP tools.
- Name the files that an answer drew on below it, and open one from there.

## Screens

- Follow `design-ui.instructions.md`, `chat-visual-style.instructions.md` and `swiftui-multiplatform.instructions.md`.
- Show projects above the folders in the macOS sidebar, the iPad sidebar and the drawer on iPhone. The history of a
  project begins with its files and its instructions, and with its name where the tabs of an iPad hide the title.
- Say before deleting a project how many files go, that they go for all devices, and that the chats stay.
- Show the state of each file in words, with the server's reason for a refusal.
- `ProjectScreen` lists every screen with sample data and without a server, for the previews and for the test that draws
  each. Keep it complete.

## Acceptance And Regression Coverage

- Follow `testing.instructions.md`. `ProjectServerDouble` stands in for the server and `ProjectFixture` for a configured
  app.
- Cover servers without projects, a changed server, a change during a load, a project from another device, names with
  signs that mean something in an address, large and empty files, failed and cancelled uploads, reading in parts without
  a gap, a model that refuses tools, a moved chat, and on-device and private chats.
- Compare ordinary chats with projects absent and available: the same prompt, tools and requests.
