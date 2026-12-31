# ETD UML

## Layers and adapters

`T` stands for each of the business entities Incident, Alert, DetectionRule, ThreatIndicator, SecurityEvent and LogSource.

```mermaid
flowchart LR
    UI[OpenUI5 frontend] --> P
    Client[API client] --> P
    AR[Approuter / XSUAA] --> P

    subgraph Presentation
        P["ApiPipeline<br/>headers, rate limit, token, errors"]
        P --> CA[AuthController]
        P --> CI[IamController]
        P --> CE["EntityController(T)"]
        P --> CS[SystemController]
    end
    subgraph Application
        UA[AuthenticationUseCase]
        UU[ManageUsersUseCase]
        UE["ManageEntitiesUseCase(T)"]
        UR[IncidentResponseUseCase]
        UC[CorrelationUseCase]
        UO[OverviewUseCase]
    end
    P --> UA
    CA --> UA
    CI --> UU
    CE --> UE
    CS --> UR
    CS --> UO
    subgraph Ports
        IU([IUserRepository])
        IR(["IRepository(T)"])
        IT([ITokenService])
        IH([IPasswordHasher])
        IL([IRateLimiter])
        IA([IAuditLog])
        IG([IThreatIntelGateway])
        IE([IEventPublisher])
        ID([IDocumentStore])
    end
    P --> IL
    UA --> IU & IT & IH & IA
    UU --> IU & IH & IA
    UE --> IR & IE
    UR --> IG
    IE -. security event stored .-> UC
    IT --- JwtTokenService
    IH --- Pbkdf2PasswordHasher
    IL --- MemoryRateLimiter
    IA --- MemoryAuditLog
    IG --- StubThreatIntelGateway
    IE --- InProcessEventBus
    IU --- DocumentUserRepository --> ID
    IR --- DR["DocumentRepository(T)"] --> ID
    ID --- ST["Memory, File, Postgres or Mongo<br/>DocumentStore"]
```

## Users and sessions

```mermaid
classDiagram
    class User {
        username
        language
        roles
        active
        mustChangePassword
        tokenVersion
        isLocked(nowIso)
    }
    class Principal {
        username
        tokenId
        tokenVersion
        mustChangePassword
        has(scope)
    }
    class AuthenticationUseCase {
        login(username, password)
        authenticate(token)
        refresh(actor)
        logout(actor)
        changePassword(actor, current, new)
        setLanguage(actor, language)
    }
    class ManageUsersUseCase {
        list(actor)
        create(actor, payload)
        update(actor, id, payload)
        revokeSessions(actor, id)
        remove(actor, id)
        auditTrail(actor, max)
    }
    AuthenticationUseCase ..> Principal : creates
    AuthenticationUseCase --> User : reads
    ManageUsersUseCase --> User : maintains
```

## Sign-in with an initial password

```mermaid
sequenceDiagram
    actor U as User
    participant F as Frontend
    participant P as ApiPipeline
    participant A as AuthenticationUseCase
    U->>F: user name, initial password
    F->>P: POST /auth/login
    P->>P: sign-in rate limit
    P->>A: login
    A-->>F: token, mustChangePassword = true
    F->>U: change password dialog
    Note over P: any other secured request is refused until then
    U->>F: new password
    F->>P: POST /auth/password
    P->>A: changePassword
    A->>A: new hash, tokenVersion + 1
    A-->>F: new token (older tokens are invalid)
```

## Secured request

```mermaid
sequenceDiagram
    participant C as Client
    participant P as ApiPipeline
    participant A as AuthenticationUseCase
    participant E as Controller and use case
    C->>P: request with bearer token
    P->>P: rate limit (429), content type (415)
    P->>A: authenticate(token)
    A->>A: signature, expiry, sign-out, tokenVersion
    A-->>P: Principal with the current roles (or 401)
    P->>E: call
    E->>E: requireScope (403), validation (400)
    E-->>C: JSON
```
