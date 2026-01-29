# WhatsTheMove API Specification

Base URL: `http://localhost:3000/api`

## Authentication
All protected endpoints require a JWT token in the Authorization header:
```
Authorization: Bearer <token>
```

---

## 📱 Auth Endpoints

### POST /auth/register
Create a new user account

**Request Body:**
```json
{
  "phoneNumber": "1234567890",
  "password": "password123",
  "handle": "johndoe",
  "firstName": "John",
  "lastName": "Doe",
  "age": 22,
  "college": "Princeton"
}
```

**Response (201):**
```json
{
  "user": {
    "id": "uuid",
    "phoneNumber": "1234567890",
    "handle": "johndoe",
    "firstName": "John",
    "lastName": "Doe",
    "age": 22,
    "college": "Princeton",
    "createdAt": "2026-01-29T...",
    "updatedAt": "2026-01-29T..."
  },
  "token": "jwt_token_here"
}
```

**Errors:**
- 400: Phone number or handle already exists
- 400: Validation error (invalid age, missing fields, etc.)

---

### POST /auth/login
Login to existing account

**Request Body:**
```json
{
  "phoneNumber": "1234567890",
  "password": "password123"
}
```

**Response (200):**
```json
{
  "user": {
    "id": "uuid",
    "phoneNumber": "1234567890",
    "handle": "johndoe",
    "firstName": "John",
    "lastName": "Doe",
    "age": 22,
    "college": "Princeton",
    "createdAt": "2026-01-29T...",
    "updatedAt": "2026-01-29T..."
  },
  "token": "jwt_token_here"
}
```

**Errors:**
- 401: Invalid credentials

---

## 👤 User Endpoints

### GET /users/me
Get current user's profile (requires auth)

**Response (200):**
```json
{
  "id": "uuid",
  "phoneNumber": "1234567890",
  "handle": "johndoe",
  "firstName": "John",
  "lastName": "Doe",
  "age": 22,
  "college": "Princeton",
  "createdAt": "2026-01-29T...",
  "updatedAt": "2026-01-29T..."
}
```

---

### PUT /users/me
Update current user's profile (requires auth)

**Request Body (all fields optional):**
```json
{
  "firstName": "John",
  "lastName": "Smith",
  "age": 23,
  "college": "Columbia",
  "handle": "newhandle"
}
```

**Response (200):**
```json
{
  "id": "uuid",
  "phoneNumber": "1234567890",
  "handle": "newhandle",
  "firstName": "John",
  "lastName": "Smith",
  "age": 23,
  "college": "Columbia",
  "createdAt": "2026-01-29T...",
  "updatedAt": "2026-01-29T..."
}
```

**Errors:**
- 400: Handle already taken
- 400: Validation error

---

### GET /users/search?q={query}
Search for users by handle or name (requires auth)

**Query Parameters:**
- `q` (required): Search query (minimum 2 characters)

**Response (200):**
```json
{
  "users": [
    {
      "id": "uuid",
      "handle": "evam",
      "displayName": "Eva Midura",
      "age": 22,
      "college": "NYU",
      "friendshipStatus": "none" | "pending_outgoing" | "pending_incoming" | "friends",
      "closeFriendStatus": "none" | "pending_outgoing" | "pending_incoming" | "close_friends"
    }
  ]
}
```

**Note:** `friendshipStatus` and `closeFriendStatus` are computed relative to the authenticated user

---

### GET /users/:userId
Get a specific user's profile (requires auth)

**Response (200):**
```json
{
  "id": "uuid",
  "handle": "evam",
  "displayName": "Eva Midura",
  "age": 22,
  "college": "NYU",
  "friendshipStatus": "friends",
  "closeFriendStatus": "close_friends"
}
```

**Errors:**
- 404: User not found

---

## 👥 Friend Request Endpoints

### GET /friends
Get all friends and pending requests (requires auth)

**Response (200):**
```json
{
  "friends": [
    {
      "id": "uuid",
      "handle": "evam",
      "displayName": "Eva Midura",
      "age": 22,
      "college": "NYU",
      "friendshipStatus": "friends",
      "closeFriendStatus": "close_friends"
    }
  ],
  "incomingRequests": [
    {
      "id": "uuid",
      "handle": "jordank",
      "displayName": "Jordan Kim",
      "age": 22,
      "college": "Penn",
      "requestedAt": "2026-01-29T..."
    }
  ],
  "outgoingRequests": [
    {
      "id": "uuid",
      "handle": "johnd",
      "displayName": "John Doe",
      "age": 24,
      "college": "Cornell",
      "requestedAt": "2026-01-29T..."
    }
  ]
}
```

---

### POST /friends/request
Send a friend request (requires auth)

**Request Body:**
```json
{
  "userId": "uuid_of_target_user"
}
```

**Response (201):**
```json
{
  "message": "Friend request sent",
  "friendship": {
    "id": "uuid",
    "requesterId": "your_uuid",
    "addresseeId": "target_uuid",
    "status": "pending",
    "createdAt": "2026-01-29T..."
  }
}
```

**Errors:**
- 400: Already friends or request already exists
- 404: User not found
- 400: Cannot send request to yourself

---

### POST /friends/accept/:friendshipId
Accept a friend request (requires auth)

**Response (200):**
```json
{
  "message": "Friend request accepted",
  "friendship": {
    "id": "uuid",
    "status": "accepted",
    "updatedAt": "2026-01-29T..."
  }
}
```

**Errors:**
- 404: Friendship not found
- 403: Not authorized (you're not the addressee)
- 400: Already accepted

---

### DELETE /friends/:friendshipId
Decline or cancel a friend request / Remove a friend (requires auth)

**Response (200):**
```json
{
  "message": "Friendship removed"
}
```

**Errors:**
- 404: Friendship not found
- 403: Not authorized

---

## ❤️ Close Friend Endpoints

### GET /close-friends
Get all close friends and pending requests (requires auth)

**Response (200):**
```json
{
  "closeFriends": [
    {
      "id": "uuid",
      "handle": "evam",
      "displayName": "Eva Midura",
      "age": 22,
      "college": "NYU"
    }
  ],
  "incomingRequests": [
    {
      "id": "uuid",
      "handle": "sarahl",
      "displayName": "Sarah Lee",
      "age": 23,
      "college": "Brown",
      "requestedAt": "2026-01-29T..."
    }
  ],
  "outgoingRequests": [
    {
      "id": "uuid",
      "handle": "clayglov",
      "displayName": "Clay Glovier",
      "age": 23,
      "college": "Columbia",
      "requestedAt": "2026-01-29T..."
    }
  ]
}
```

---

### POST /close-friends/request
Send a close friend request (requires auth)

**Note:** Users must already be friends to send close friend requests

**Request Body:**
```json
{
  "userId": "uuid_of_friend"
}
```

**Response (201):**
```json
{
  "message": "Close friend request sent",
  "closeFriendship": {
    "id": "uuid",
    "requesterId": "your_uuid",
    "addresseeId": "target_uuid",
    "status": "pending",
    "createdAt": "2026-01-29T..."
  }
}
```

**Errors:**
- 400: Not friends with this user
- 400: Already close friends or request exists
- 404: User not found

---

### POST /close-friends/accept/:closeFriendshipId
Accept a close friend request (requires auth)

**Response (200):**
```json
{
  "message": "Close friend request accepted",
  "closeFriendship": {
    "id": "uuid",
    "status": "accepted",
    "updatedAt": "2026-01-29T..."
  }
}
```

**Errors:**
- 404: Close friendship not found
- 403: Not authorized
- 400: Already accepted

---

### DELETE /close-friends/:closeFriendshipId
Decline/cancel close friend request or remove close friend (requires auth)

**Response (200):**
```json
{
  "message": "Close friendship removed"
}
```

**Errors:**
- 404: Close friendship not found
- 403: Not authorized

---

## 📍 Venue Endpoints

### GET /venues/recommendations
Get personalized venue recommendations (requires auth)

**Response (200):**
```json
{
  "venues": [
    {
      "id": "uuid",
      "name": "Grey Lady",
      "address": "77 Delancey St",
      "matchPercentage": 92
    },
    {
      "id": "uuid",
      "name": "Brass Monkey",
      "address": "55 Little W 12th St",
      "matchPercentage": 87
    },
    {
      "id": "uuid",
      "name": "Phebes",
      "address": "359 Bowery",
      "matchPercentage": 81
    },
    {
      "id": "uuid",
      "name": "Kind Regards",
      "address": "40 Ave B",
      "matchPercentage": 76
    }
  ]
}
```

**Note:** For MVP, returns 4 random venues with random match percentages (60-95%)

---

## 🔒 Error Response Format

All errors follow this structure:

```json
{
  "error": {
    "message": "Human-readable error message",
    "code": "ERROR_CODE",
    "details": {} // Optional additional context
  }
}
```

Common HTTP status codes:
- 200: Success
- 201: Created
- 400: Bad Request (validation error, business logic error)
- 401: Unauthorized (missing or invalid token)
- 403: Forbidden (authenticated but not authorized)
- 404: Not Found
- 500: Internal Server Error

---

## 📝 Notes

1. **displayName** in responses is computed as `${firstName} ${lastName}`
2. **JWT tokens** expire after 30 days
3. All timestamps are in ISO 8601 format with timezone
4. Phone numbers are stored without formatting (digits only)
5. Handles are case-insensitive for uniqueness but case-preserving
6. Minimum handle length: 3 characters, maximum: 30 characters
7. Handle format: alphanumeric + underscores only
