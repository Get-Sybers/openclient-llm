# Improvements

This file tracks optional follow-up work that is not part of the current project contract. Specifications must describe
supported behavior and invariants, not pending improvements.

## Networking

- Redact or remove the short undecodable SSE payload preview currently emitted by `ChatRepository` debug logging.

## Projects

- Save files into a project from the Share Extension. It does not know the projects, so a shared file still becomes an
  attachment of a new chat.
- Recognize the text of scans on the device before the upload. The server refuses a PDF without text.
- Bring back the folder of a project when it was deleted while another server was configured. Its deletion marker keeps the
  folder from being created again, and new chats of the project are then not filed in it.
