const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const axios = require('axios');
const User = require('../models/User');
const { authenticate, generateToken } = require('../middleware/auth');

const router = express.Router();

const serializeUser = (user) => ({
  id: user._id,
  email: user.email,
  displayName: user.displayName,
  firstName: user.firstName,
  lastName: user.lastName,
  areaCode: user.areaCode,
  phone: user.phone,
  profileImageUrl: user.profileImageUrl,
  plan: user.plan,
  subscriptionStatus: user.subscriptionStatus,
  subscriptionEndsAt: user.subscriptionEndsAt,
  cancelAtPeriodEnd: Boolean(user.cancelAtPeriodEnd),
  planLimits: user.planLimits,
  remainingAnalyses: user.getRemainingAnalyses(),
  remainingShuffles: user.getRemainingShuffles()
});

/**
 * @route   POST /api/auth/social-login
 * @desc    Handle social login (Apple/Google)
 * @access  Public
 * @note    DISABLED - Social login is temporarily disabled. Use email/password instead.
 */
router.post('/social-login', async (req, res) => {
  // ============================================
  // SOCIAL LOGIN DISABLED
  // ============================================
  return res.status(503).json({
    success: false,
    error: 'Social login is temporarily unavailable. Please use email/password.',
    code: 'SOCIAL_LOGIN_DISABLED'
  });
  
  /* ORIGINAL CODE - COMMENTED OUT FOR NOW
  try {
    const { provider, token, email, displayName, socialId, profileImageUrl } = req.body;
    
    console.log(`\n[Auth] 🔐 Social login attempt: provider=${provider}`);
    
    // Validate required fields
    if (!provider || !['apple', 'google'].includes(provider)) {
      return res.status(400).json({
        success: false,
        error: 'Invalid provider. Must be "apple" or "google".',
        code: 'INVALID_PROVIDER'
      });
    }
    
    if (!token && !socialId) {
      return res.status(400).json({
        success: false,
        error: 'Token or socialId is required.',
        code: 'MISSING_CREDENTIALS'
      });
    }
    
    if (!email) {
      return res.status(400).json({
        success: false,
        error: 'Email is required.',
        code: 'MISSING_EMAIL'
      });
    }
    
    // Verify the token with provider (in production)
    let verifiedData = { email, socialId, displayName, profileImageUrl };
    
    if (token) {
      try {
        if (provider === 'google') {
          verifiedData = await verifyGoogleToken(token);
        } else if (provider === 'apple') {
          verifiedData = await verifyAppleToken(token);
        }
      } catch (verifyError) {
        console.error(`[Auth] ❌ Token verification failed:`, verifyError.message);
        if (process.env.NODE_ENV === 'production') {
          return res.status(401).json({
            success: false,
            error: 'Token verification failed.',
            code: 'TOKEN_INVALID'
          });
        }
        console.log('[Auth] ⚠️ DEV MODE: Proceeding without token verification');
      }
    }
    
    // Find or create user
    const { user, isNewUser } = await User.findOrCreateBySocial(
      provider,
      verifiedData.socialId || socialId,
      verifiedData.email || email,
      verifiedData.displayName || displayName,
      verifiedData.profileImageUrl || profileImageUrl
    );
    
    // Generate JWT token
    const jwtToken = generateToken(user);
    
    console.log(`[Auth] ✅ Login successful: userId=${user._id}, isNew=${isNewUser}`);
    
    res.status(isNewUser ? 201 : 200).json({
      success: true,
      message: isNewUser ? 'Account created successfully' : 'Login successful',
      data: {
        token: jwtToken,
        user: {
          id: user._id,
          email: user.email,
          displayName: user.displayName,
          profileImageUrl: user.profileImageUrl,
          plan: user.plan,
          planLimits: user.planLimits,
          remainingAnalyses: user.getRemainingAnalyses(),
          isNewUser
        }
      }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Social login error:', error);
    res.status(500).json({
      success: false,
      error: 'Authentication failed. Please try again.',
      code: 'AUTH_ERROR'
    });
  }
  */
});

/**
 * @route   POST /api/auth/register
 * @desc    Register new user with email/password
 * @access  Public
 */
router.post('/register', async (req, res) => {
  try {
    const { email, password, displayName, firstName, lastName, areaCode, phone } = req.body;
    
    console.log(`[Auth] 📝 Registration attempt: email=${email}`);
    
    // Validate
    if (!email || !password) {
      return res.status(400).json({
        success: false,
        error: 'Email and password are required.',
        code: 'MISSING_FIELDS'
      });
    }
    
    if (password.length < 8) {
      return res.status(400).json({
        success: false,
        error: 'Password must be at least 8 characters.',
        code: 'WEAK_PASSWORD'
      });
    }
    
    // Check if user exists
    const existingUser = await User.findOne({ email: email.toLowerCase() });
    if (existingUser) {
      return res.status(409).json({
        success: false,
        error: 'An account with this email already exists.',
        code: 'EMAIL_EXISTS'
      });
    }
    
    // Hash password
    const salt = await bcrypt.genSalt(12);
    const passwordHash = await bcrypt.hash(password, salt);

    const normalizedFirst = firstName?.trim();
    const normalizedLast = lastName?.trim();
    const normalizedDisplayName = (displayName || `${normalizedFirst || ''} ${normalizedLast || ''}`).trim() || undefined;
    
    // Create user
    const user = await User.create({
      email: email.toLowerCase(),
      passwordHash,
      displayName: normalizedDisplayName,
      firstName: normalizedFirst,
      lastName: normalizedLast,
      areaCode,
      phone,
      authProvider: 'email',
      lastLoginAt: new Date()
    });
    
    // Generate token
    const token = generateToken(user);
    
    console.log(`[Auth] ✅ Registration successful: userId=${user._id}`);
    
    res.status(201).json({
      success: true,
      message: 'Account created successfully',
      data: {
        token,
        user: serializeUser(user)
      }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Registration error:', error);
    res.status(500).json({
      success: false,
      error: 'Registration failed. Please try again.',
      code: 'REGISTRATION_ERROR'
    });
  }
});

/**
 * @route   POST /api/auth/login
 * @desc    Login with email/password
 * @access  Public
 */
router.post('/login', async (req, res) => {
  try {
    const { email, password } = req.body;
    
    console.log(`[Auth] 🔑 Login attempt: email=${email}`);
    
    if (!email || !password) {
      return res.status(400).json({
        success: false,
        error: 'Email and password are required.',
        code: 'MISSING_FIELDS'
      });
    }
    
    // Find user with password
    const user = await User.findOne({ email: email.toLowerCase() }).select('+passwordHash');
    
    // ============================================
    // EXPLICIT ERROR: User not found (404)
    // ============================================
    if (!user) {
      console.log(`[Auth] ❌ User not found: ${email}`);
      return res.status(404).json({
        success: false,
        error: 'User not found. Please check your email or create an account.',
        code: 'USER_NOT_FOUND'
      });
    }
    
    // Check if user has password (might be social-only account)
    if (!user.passwordHash) {
      return res.status(401).json({
        success: false,
        error: 'This account uses social login. Please sign in with your social provider.',
        code: 'SOCIAL_ACCOUNT'
      });
    }
    
    // Verify password
    const isMatch = await bcrypt.compare(password, user.passwordHash);
    
    // ============================================
    // EXPLICIT ERROR: Wrong password (401)
    // ============================================
    if (!isMatch) {
      console.log(`[Auth] ❌ Invalid password for: ${email}`);
      return res.status(401).json({
        success: false,
        error: 'Incorrect password. Please try again.',
        code: 'INVALID_PASSWORD'
      });
    }
    
    // Check if active
    if (!user.isActive) {
      return res.status(403).json({
        success: false,
        error: 'Account has been deactivated.',
        code: 'ACCOUNT_DEACTIVATED'
      });
    }
    
    // Update last login (avoid full-document validation on legacy records)
    await User.updateOne(
      { _id: user._id },
      { $set: { lastLoginAt: new Date() } },
      { runValidators: false }
    );
    
    // Generate token
    const token = generateToken(user);
    
    console.log(`[Auth] ✅ Login successful: userId=${user._id}`);
    
    res.json({
      success: true,
      message: 'Login successful',
      data: {
        token,
        user: serializeUser(user)
      }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Login error:', error);
    res.status(500).json({
      success: false,
      error: 'Login failed. Please try again.',
      code: 'LOGIN_ERROR'
    });
  }
});

/**
 * @route   GET /api/auth/me
 * @desc    Get current user profile
 * @access  Private
 */
router.get('/me', authenticate, async (req, res) => {
  try {
    const user = req.user;
    
    const serialized = serializeUser(user);

    res.json({
      success: true,
      data: {
        ...serialized,
        totalAnalysesCount: user.totalAnalysesCount,
        subscriptionStatus: user.subscriptionStatus,
        subscriptionEndsAt: user.subscriptionEndsAt,
        createdAt: user.createdAt
      }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Get profile error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to get profile.',
      code: 'PROFILE_ERROR'
    });
  }
});

/**
 * @route   PUT /api/auth/me
 * @desc    Update current user profile
 * @access  Private
 */
router.put('/me', authenticate, async (req, res) => {
  try {
    const { displayName, preferences, firstName, lastName, areaCode, phone } = req.body;
    const user = req.user;
    
    if (displayName !== undefined) {
      user.displayName = displayName?.trim();
    }

    if (firstName !== undefined) {
      user.firstName = firstName?.trim();
    }

    if (lastName !== undefined) {
      user.lastName = lastName?.trim();
    }

    if (areaCode !== undefined) {
      user.areaCode = areaCode;
    }

    if (phone !== undefined) {
      user.phone = phone;
    }

    // Auto-fill displayName if missing
    if (!user.displayName) {
      const combined = `${user.firstName || ''} ${user.lastName || ''}`.trim();
      if (combined) {
        user.displayName = combined;
      }
    }
    
    if (preferences) {
      user.preferences = { ...user.preferences, ...preferences };
    }
    
    await user.save();
    
    res.json({
      success: true,
      message: 'Profile updated successfully',
      data: {
        ...serializeUser(user),
        preferences: user.preferences
      }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Update profile error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to update profile.',
      code: 'UPDATE_ERROR'
    });
  }
});

/**
 * @route   POST /api/auth/refresh
 * @desc    Refresh JWT token
 * @access  Private
 */
router.post('/refresh', authenticate, async (req, res) => {
  try {
    const user = req.user;
    const token = generateToken(user);
    
    res.json({
      success: true,
      data: { token }
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Refresh token error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to refresh token.',
      code: 'REFRESH_ERROR'
    });
  }
});

/**
 * @route   DELETE /api/auth/me
 * @desc    Delete/deactivate account
 * @access  Private
 */
router.delete('/me', authenticate, async (req, res) => {
  try {
    const user = req.user;
    
    // Soft delete - deactivate account
    user.isActive = false;
    user.email = `deleted_${user._id}_${user.email}`;
    await user.save();
    
    console.log(`[Auth] 🗑️ Account deactivated: userId=${user._id}`);
    
    res.json({
      success: true,
      message: 'Account has been deactivated.'
    });
    
  } catch (error) {
    console.error('[Auth] ❌ Delete account error:', error);
    res.status(500).json({
      success: false,
      error: 'Failed to delete account.',
      code: 'DELETE_ERROR'
    });
  }
});

// ============================================
// HELPER FUNCTIONS
// ============================================

/**
 * Verify Google ID token
 */
async function verifyGoogleToken(token) {
  const response = await axios.get(
    `https://oauth2.googleapis.com/tokeninfo?id_token=${token}`
  );
  
  const data = response.data;
  
  // Verify audience matches our client ID
  if (data.aud !== process.env.GOOGLE_CLIENT_ID) {
    throw new Error('Invalid audience');
  }
  
  return {
    socialId: data.sub,
    email: data.email,
    displayName: data.name,
    profileImageUrl: data.picture
  };
}

/**
 * Verify Apple ID token
 * Note: In production, verify against Apple's public keys
 */
async function verifyAppleToken(token) {
  // Decode the JWT (without verification for now)
  // In production: Verify signature using Apple's public keys from
  // https://appleid.apple.com/auth/keys
  
  const parts = token.split('.');
  if (parts.length !== 3) {
    throw new Error('Invalid token format');
  }
  
  const payload = JSON.parse(Buffer.from(parts[1], 'base64').toString());
  
  // Verify issuer
  if (payload.iss !== 'https://appleid.apple.com') {
    throw new Error('Invalid issuer');
  }
  
  // Verify audience
  if (payload.aud !== process.env.APPLE_CLIENT_ID) {
    throw new Error('Invalid audience');
  }
  
  // Check expiration
  if (payload.exp * 1000 < Date.now()) {
    throw new Error('Token expired');
  }
  
  return {
    socialId: payload.sub,
    email: payload.email,
    displayName: null, // Apple doesn't always provide name
    profileImageUrl: null
  };
}

module.exports = router;
