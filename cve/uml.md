# UML

## Layers

```mermaid
flowchart LR
    UI[OpenUI5 app] -->|REST, JWT| HTTP[presentation/http]
    HTTP --> UC[application/usecases]
    UC --> D[domain]
    UC --> P[ports]
    PE[persistence] -.implements.-> P
    I[infrastructure/security] -.implements.-> P
    C[infrastructure/container] --> HTTP & UC & PE & I
```

## Domain

```mermaid
classDiagram
    Vulnerability "1" <-- "*" Finding
    Asset "1" <-- "*" Finding
    User "1" <-- "*" Session
    class Vulnerability { cveId; title; cvssVector; cvssScore; severity; exploited; status }
    class Asset { name; product; productVersion; owner; criticality }
    class Finding { status; assignee; dueOn; comment }
    class User { username; role; active; mustChangePassword; passwordHash }
    class Session { refreshHash; previousHash; expiresAt }
```

## Session

```mermaid
sequenceDiagram
    participant B as Browser
    participant S as Service
    B->>S: POST auth/login
    S-->>B: access token (body), refresh token (HttpOnly cookie)
    B->>S: GET findings, Bearer token
    S-->>B: 401 after 10 minutes
    B->>S: POST auth/refresh with cookie
    S-->>B: new access token, new cookie
    Note over B,S: an old refresh token ends the session
```
