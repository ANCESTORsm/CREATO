# CREATO Backend

AI-powered social media assistant backend for CREATO.

## 🚀 Features

- **Smart Image Analysis**: Upload up to 50 photos, AI analyzes and selects the best ones
- **Batch Processing**: Handles OpenAI API limits by chunking images into manageable batches
- **Vibe Detection**: AI determines the mood/aesthetic of your photos
- **Caption Generation**: Multiple caption options with hashtags
- **Music Recommendations**: Spotify integration for vibe-matching songs
- **Subscription Management**: Stripe integration for Pro/Ultra plans

## 📋 Prerequisites

- Node.js 18+
- MongoDB (local or Atlas)
- OpenAI API key
- Spotify Developer credentials (optional)
- Stripe account (optional)

## 🛠️ Setup

### 1. Install Dependencies

```bash
cd backend
npm install
```

### 2. Configure Environment

Copy the example environment file and fill in your values:

```bash
cp env.example .env
```

Required variables:
- `MONGODB_URI` - MongoDB connection string
- `JWT_SECRET` - Secret for JWT tokens (generate a strong random string)
- `OPENAI_API_KEY` - Your OpenAI API key

Optional variables:
- `SPOTIFY_CLIENT_ID` / `SPOTIFY_CLIENT_SECRET` - For music recommendations
- `STRIPE_SECRET_KEY` / `STRIPE_WEBHOOK_SECRET` - For payments

### 3. Start MongoDB

If using local MongoDB:

```bash
mongod
```

### 4. Run the Server

Development mode (with auto-reload):
```bash
npm run dev
```

Production mode:
```bash
npm start
```

## 📚 API Endpoints

### Authentication

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/api/auth/social-login` | Social login (Apple/Google) |
| POST | `/api/auth/register` | Register with email/password |
| POST | `/api/auth/login` | Login with email/password |
| GET | `/api/auth/me` | Get current user profile |
| PUT | `/api/auth/me` | Update user profile |
| POST | `/api/auth/refresh` | Refresh JWT token |

### Image Analysis

| Method | Endpoint | Description |
|--------|----------|-------------|
| POST | `/api/analyze` | Analyze images (JSON with base64) |
| POST | `/api/analyze/upload` | Analyze uploaded files |
| GET | `/api/analyze/sessions` | Get user's analysis sessions |
| GET | `/api/analyze/sessions/:id` | Get specific session |
| DELETE | `/api/analyze/sessions/:id` | Delete a session |
| PUT | `/api/analyze/sessions/:id/favorite` | Toggle favorite |
| GET | `/api/analyze/shared/:shareLink` | Get shared session |

### Subscription

| Method | Endpoint | Description |
|--------|----------|-------------|
| GET | `/api/subscription/plans` | Get available plans |
| POST | `/api/subscription/checkout` | Create Stripe checkout |
| GET | `/api/subscription/status` | Get subscription status |
| POST | `/api/subscription/portal` | Get Stripe customer portal |
| POST | `/api/subscription/cancel` | Cancel subscription |
| POST | `/api/subscription/webhook` | Stripe webhook handler |

## 🎯 Usage Example

### Analyzing Images

```bash
curl -X POST http://localhost:3000/api/analyze \
  -H "Authorization: Bearer YOUR_JWT_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{
    "images": [
      { "base64": "..." },
      { "base64": "..." }
    ],
    "selectTop": 5
  }'
```

### Response

```json
{
  "success": true,
  "data": {
    "sessionId": "...",
    "selectedImages": [...],
    "vibe": {
      "primary": "Adventurous",
      "secondary": "Nostalgic",
      "keywords": ["travel", "sunset", "freedom"]
    },
    "captions": {
      "short": "Chasing horizons ✨",
      "medium": "Some moments deserve...",
      "hashtags": ["#travel", "#adventure"]
    },
    "songs": [...]
  }
}
```

## 📊 Plan Limits

| Plan | Max Photos | Daily Limit | Select Top |
|------|------------|-------------|------------|
| Free | 10 | 3 | 5 |
| Pro | 30 | 50 | 10 |
| Ultra | 50 | Unlimited | 10 |

## 🔧 Architecture

```
backend/
├── index.js              # Main server entry
├── models/
│   ├── User.js           # User schema
│   └── SavedSession.js   # Analysis session schema
├── routes/
│   ├── auth.js           # Authentication routes
│   ├── analyze.js        # Image analysis routes
│   └── subscription.js   # Stripe subscription routes
├── middleware/
│   └── auth.js           # JWT authentication
├── services/
│   ├── openai.js         # OpenAI Vision API
│   └── spotify.js        # Spotify API
└── env.example           # Environment template
```

## 🔄 Batch Processing Flow

1. **Receive Images**: Accept up to 50 images (based on plan)
2. **Validate**: Check plan limits, image formats
3. **Preprocess**: Resize images to 1024px max, compress to JPEG
4. **Chunk**: Split into batches of 5 images
5. **Analyze**: Send each batch to OpenAI Vision
6. **Aggregate**: Collect all scores from all batches
7. **Sort & Select**: Select top N images by score
8. **Generate**: Create vibe, captions, music recommendations
9. **Save**: Store results in SavedSession
10. **Return**: Send curated results to client

## 🐛 Debugging

The server logs each step of batch processing:

```
[OpenAI] 🚀 STARTING BATCH PROCESSING
[OpenAI] Total images: 30
[OpenAI] Batch size: 5
[OpenAI] Created 6 batches
[OpenAI] 📷 Processing Batch 1/6 (5 images)...
[OpenAI] ✅ Batch 1 response received
...
[OpenAI] ✅ BATCH PROCESSING COMPLETE
[OpenAI] Processing time: 12.34s
```

## 🚧 TODO

- [ ] Add rate limiting middleware
- [ ] Implement Apple/Google token verification
- [ ] Add email notifications
- [ ] Add WebSocket for real-time progress
- [ ] Implement caching layer
- [ ] Add comprehensive testing

## 📝 License

All rights reserved. See [LICENSE](../LICENSE).

