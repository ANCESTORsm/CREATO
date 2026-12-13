# CREATO: AI photo selector & music recommender

An iOS app that helps you choose photos for a social media post. You pick up to 50 photos; an AI vision model selects the strongest ones, detects the overall vibe, suggests captions and recommends a matching song that opens in Spotify or Apple Music.

## Tech stack

- **iOS app:** Swift, SwiftUI, PhotosUI, email and social login
- **Backend:** Node.js, Express, MongoDB (Mongoose), JWT authentication
- **AI:** OpenAI vision models, with photos sent in batches to stay within API limits
- **Music:** iTunes Search API and Spotify
- **Payments:** Stripe subscriptions (Pro / Ultra plans) with webhooks and daily usage limits

## Project structure

```
PhotoSelector/            iOS app source (SwiftUI views, models, API client)
PhotoSelector.xcodeproj   Xcode project
backend/                  REST API: auth, photo analysis, saved sessions, subscriptions
```

## Running locally

1. **Backend**
   ```bash
   cd backend
   npm install
   cp env.example .env   # fill in your own keys
   npm run dev
   ```
2. **iOS app:** open `PhotoSelector.xcodeproj` in Xcode, set `APIConfig.baseURL` in `PhotoSelector/Config.swift` to your backend address, then run on a simulator or device.

See `backend/README.md` for the full API and environment setup.

## License

© 2025-2026 Ata Mert Değirmenci. All rights reserved. This code is shared for portfolio purposes only; see [LICENSE](LICENSE).
