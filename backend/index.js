/**
 * CREATO Backend Server
 * AI-powered social media assistant
 * 
 * @author CREATO Team
 * @version 1.0.0
 */

require('dotenv').config();
const express = require('express');
const mongoose = require('mongoose');
const cors = require('cors');
const bodyParser = require('body-parser');

// Import routes
const authRoutes = require('./routes/auth');
const analyzeRoutes = require('./routes/analyze');
const subscriptionRoutes = require('./routes/subscription');
const verifyCheckoutSession = subscriptionRoutes.verifyCheckoutSession;

// Initialize Express app
const app = express();
app.set('trust proxy', 1);

// ============================================
// CONFIGURATION
// ============================================
const PORT = process.env.PORT || 3000;
const MONGODB_URI = process.env.MONGODB_URI || process.env.MONGO_URI || 'mongodb://localhost:27017/creato';

const getBaseUrl = (req) => {
  if (process.env.PUBLIC_BASE_URL) return process.env.PUBLIC_BASE_URL;
  return `${req.protocol}://${req.get('host')}`;
};

// ============================================
// MIDDLEWARE
// ============================================

// CORS configuration
app.use(cors({
  origin: process.env.CORS_ORIGIN === '*' 
    ? '*' 
    : (process.env.CORS_ORIGIN || '').split(',').map(o => o.trim()),
  credentials: true,
  methods: ['GET', 'POST', 'PUT', 'DELETE', 'PATCH', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'X-Requested-With']
}));

// Body parser with 50MB limit for image uploads
app.use(bodyParser.json({ 
  limit: '50mb',
  verify: (req, res, buf) => {
    // Store raw body for Stripe webhook verification
    if (req.originalUrl === '/api/subscription/webhook') {
      req.rawBody = buf;
    }
  }
}));
app.use(bodyParser.urlencoded({ limit: '50mb', extended: true }));

// Request logging middleware
app.use((req, res, next) => {
  const timestamp = new Date().toISOString();
  console.log(`[${timestamp}] ${req.method} ${req.path}`);
  next();
});

// ============================================
// HEALTH CHECK
// ============================================
app.get('/', (req, res) => {
  res.json({
    success: true,
    message: '🚀 CREATO Backend API',
    version: '1.0.0',
    status: 'running',
    timestamp: new Date().toISOString()
  });
});

app.get('/health', async (req, res) => {
  const healthcheck = {
    uptime: process.uptime(),
    message: 'OK',
    timestamp: new Date().toISOString(),
    services: {
      server: 'healthy',
      database: mongoose.connection.readyState === 1 ? 'connected' : 'disconnected'
    }
  };
  
  try {
    // Test database connection
    if (mongoose.connection.readyState === 1) {
      await mongoose.connection.db.admin().ping();
    }
    res.status(200).json(healthcheck);
  } catch (error) {
    healthcheck.services.database = 'unhealthy';
    healthcheck.message = 'Database connection issue';
    res.status(503).json(healthcheck);
  }
});

// ============================================
// SUBSCRIPTION SUCCESS/CANCEL PAGES
// ============================================
app.get('/subscription/success', async (req, res) => {
  const sessionId = req.query.session_id || req.query.sessionId || '';
  let verificationNote = 'Payment completed. You can safely return to the app.';

  if (sessionId && typeof verifyCheckoutSession === 'function') {
    try {
      const result = await verifyCheckoutSession(sessionId);
      verificationNote = `Subscription verified${result?.plan ? ` • Plan: ${result.plan}` : ''}.`;
      console.log(`[Stripe] ✅ Success page verification for session ${sessionId}`);
    } catch (err) {
      console.error('[Stripe] ⚠️ Success page verification failed:', err.message);
      verificationNote = 'Payment received. If your plan is not updated, reopen CREATO.';
    }
  }

  const deepLink = `creato://subscription/success?session_id=${sessionId}`;
  res.setHeader('Content-Type', 'text/html');
  res.send(`
    <!doctype html>
    <html>
      <head>
        <meta charset="utf-8"/>
        <meta name="viewport" content="width=device-width, initial-scale=1"/>
        <title>Payment Successful</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial; padding: 24px; background:#0b0b0b; color:#fff; }
          .card { max-width:520px; margin: 40px auto; background:#141414; padding:24px; border-radius:16px; }
          .btn { display:inline-block; margin-top:18px; padding:12px 16px; background:#7c3aed; color:#fff; border-radius:12px; text-decoration:none; }
          .muted { color:#bdbdbd; font-size:14px; margin-top:10px;}
        </style>
      </head>
      <body>
        <div class="card">
          <h2>✅ Payment Successful</h2>
          <p>${verificationNote}</p>
          <p class="muted">You can now return to the app safely.</p>
          <a class="btn" href="${deepLink}">Return to CREATO</a>
          <p class="muted">If the app didn't open automatically, tap the button above.</p>
        </div>
        <script>
          setTimeout(() => { window.location.href = "${deepLink}"; }, 800);
        </script>
      </body>
    </html>
  `);
});

app.get('/subscription/cancel', (req, res) => {
  const deepLink = 'creato://subscription/cancel';
  res.setHeader('Content-Type', 'text/html');
  res.send(`
    <!doctype html>
    <html>
      <head>
        <meta charset="utf-8"/>
        <meta name="viewport" content="width=device-width, initial-scale=1"/>
        <title>Payment Cancelled</title>
        <style>
          body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial; padding: 24px; background:#0b0b0b; color:#fff; }
          .card { max-width:520px; margin: 40px auto; background:#141414; padding:24px; border-radius:16px; }
          .btn { display:inline-block; margin-top:18px; padding:12px 16px; background:#374151; color:#fff; border-radius:12px; text-decoration:none; }
          .muted { color:#bdbdbd; font-size:14px; margin-top:10px;}
        </style>
      </head>
      <body>
        <div class="card">
          <h2>❌ Payment Cancelled</h2>
          <p>You cancelled the checkout. No charges were made.</p>
          <a class="btn" href="${deepLink}">Return to CREATO</a>
        </div>
        <script>
          setTimeout(() => { window.location.href = "${deepLink}"; }, 800);
        </script>
      </body>
    </html>
  `);
});

// ============================================
// API ROUTES
// ============================================
app.use('/api/auth', authRoutes);
app.use('/api/analyze', analyzeRoutes);
app.use('/api/subscription', subscriptionRoutes);

// ============================================
// ERROR HANDLING
// ============================================

// 404 handler
app.use((req, res) => {
  res.status(404).json({
    success: false,
    error: 'Endpoint not found',
    code: 'NOT_FOUND',
    path: req.path
  });
});

// Global error handler
app.use((err, req, res, next) => {
  console.error('🔥 Unhandled Error:', err);
  
  // Multer file size error
  if (err.code === 'LIMIT_FILE_SIZE') {
    return res.status(400).json({
      success: false,
      error: 'File too large. Maximum size is 10MB per file.',
      code: 'FILE_TOO_LARGE'
    });
  }
  
  // Multer file count error
  if (err.code === 'LIMIT_FILE_COUNT') {
    return res.status(400).json({
      success: false,
      error: 'Too many files. Maximum is 50 files.',
      code: 'TOO_MANY_FILES'
    });
  }
  
  // Mongoose validation error
  if (err.name === 'ValidationError') {
    const messages = Object.values(err.errors).map(e => e.message);
    return res.status(400).json({
      success: false,
      error: messages.join(', '),
      code: 'VALIDATION_ERROR'
    });
  }
  
  // Mongoose duplicate key error
  if (err.code === 11000) {
    const field = Object.keys(err.keyValue)[0];
    return res.status(409).json({
      success: false,
      error: `${field} already exists.`,
      code: 'DUPLICATE_KEY'
    });
  }
  
  // Default error
  res.status(err.status || 500).json({
    success: false,
    error: process.env.NODE_ENV === 'development' 
      ? err.message 
      : 'An unexpected error occurred',
    code: 'INTERNAL_ERROR',
    ...(process.env.NODE_ENV === 'development' && { stack: err.stack })
  });
});

// ============================================
// DATABASE CONNECTION
// ============================================
const connectDB = async () => {
  try {
    console.log('\n📦 Connecting to MongoDB...');
    console.log(`   URI: ${MONGODB_URI.replace(/\/\/.*@/, '//<credentials>@')}`);
    
    await mongoose.connect(MONGODB_URI, {
      // These options are now default in Mongoose 6+
      // but included for clarity
    });
    
    console.log('✅ MongoDB connected successfully');
    console.log(`   Database: ${mongoose.connection.db.databaseName}`);
    
  } catch (error) {
    console.error('❌ MongoDB connection error:', error.message);
    console.error('   Make sure MongoDB is running and the URI is correct.');
    process.exit(1);
  }
};

// Handle MongoDB connection events
mongoose.connection.on('disconnected', () => {
  console.log('⚠️ MongoDB disconnected');
});

mongoose.connection.on('reconnected', () => {
  console.log('✅ MongoDB reconnected');
});

// ============================================
// SERVER STARTUP
// ============================================
const startServer = async () => {
  // Print ASCII banner
  console.log(`
╔═══════════════════════════════════════════════════════════╗
║                                                           ║
║     ██████╗██████╗ ███████╗ █████╗ ████████╗ ██████╗      ║
║    ██╔════╝██╔══██╗██╔════╝██╔══██╗╚══██╔══╝██╔═══██╗     ║
║    ██║     ██████╔╝█████╗  ███████║   ██║   ██║   ██║     ║
║    ██║     ██╔══██╗██╔══╝  ██╔══██║   ██║   ██║   ██║     ║
║    ╚██████╗██║  ██║███████╗██║  ██║   ██║   ╚██████╔╝     ║
║     ╚═════╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝   ╚═╝    ╚═════╝      ║
║                                                           ║
║           AI-Powered Social Media Assistant               ║
║                                                           ║
╚═══════════════════════════════════════════════════════════╝
  `);
  
  console.log('🔧 Environment:', process.env.NODE_ENV || 'development');
  console.log('📍 Port:', PORT);
  console.log('');
  
  // Validate required environment variables
  const requiredEnvVars = [
    'JWT_SECRET',
    'OPENAI_API_KEY'
  ];
  
  const missingVars = requiredEnvVars.filter(v => !process.env[v]);
  
  if (missingVars.length > 0) {
    console.warn('⚠️  Missing required environment variables:');
    missingVars.forEach(v => console.warn(`   - ${v}`));
    console.warn('   Some features may not work correctly.\n');
  }
  
  // Optional warnings
  if (!process.env.STRIPE_SECRET_KEY) {
    console.warn('⚠️  STRIPE_SECRET_KEY not set - payments disabled');
  }
  if (!process.env.SPOTIFY_CLIENT_ID || !process.env.SPOTIFY_CLIENT_SECRET) {
    console.warn('⚠️  Spotify credentials not set - music recommendations disabled');
  }
  
  // Connect to database
  await connectDB();
  
  // Start HTTP server
  app.listen(PORT, () => {
    console.log(`\n🚀 Server running on http://localhost:${PORT}`);
    console.log('\n📚 API Endpoints:');
    console.log('   POST /api/auth/social-login    - Social login (Apple/Google)');
    console.log('   POST /api/auth/register        - Register with email');
    console.log('   POST /api/auth/login           - Login with email');
    console.log('   GET  /api/auth/me              - Get current user');
    console.log('   POST /api/analyze              - Analyze images');
    console.log('   POST /api/analyze/upload       - Upload & analyze files');
    console.log('   GET  /api/analyze/sessions     - Get user sessions');
    console.log('   POST /api/subscription/checkout - Create checkout');
    console.log('   GET  /api/subscription/status  - Get subscription status');
    console.log('\n✨ Ready to process images!\n');
  });
};

// Handle graceful shutdown
process.on('SIGTERM', async () => {
  console.log('\n🛑 SIGTERM received. Shutting down gracefully...');
  await mongoose.connection.close();
  process.exit(0);
});

process.on('SIGINT', async () => {
  console.log('\n🛑 SIGINT received. Shutting down gracefully...');
  await mongoose.connection.close();
  process.exit(0);
});

// Handle uncaught exceptions
process.on('uncaughtException', (error) => {
  console.error('💥 Uncaught Exception:', error);
  process.exit(1);
});

process.on('unhandledRejection', (reason, promise) => {
  console.error('💥 Unhandled Rejection at:', promise, 'reason:', reason);
});

// Start the server
startServer();

module.exports = app;
