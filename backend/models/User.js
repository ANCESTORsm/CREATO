const mongoose = require('mongoose');

/**
 * User Schema for CREATO
 * Handles authentication, subscription plans, and usage tracking
 */
const userSchema = new mongoose.Schema({
  // ============================================
  // AUTHENTICATION FIELDS
  // ============================================
  email: {
    type: String,
    required: true,
    unique: true,
    lowercase: true,
    trim: true,
    match: [/^\S+@\S+\.\S+$/, 'Please enter a valid email address']
  },
  
  // For email/password authentication
  passwordHash: {
    type: String,
    select: false // Don't include in queries by default
  },
  
  // OAuth provider information
  authProvider: {
    type: String,
    enum: ['email', 'apple', 'google'],
    default: 'email'
  },
  
  // Social OAuth ID (Apple/Google sub)
  socialId: {
    type: String,
    sparse: true, // Allows null but unique when present
    index: true
  },

  // ============================================
  // USER PROFILE
  // ============================================
  firstName: {
    type: String,
    trim: true,
    maxlength: 100
  },
  
  lastName: {
    type: String,
    trim: true,
    maxlength: 100
  },

  areaCode: {
    type: String,
    trim: true,
    maxlength: 10
  },

  phone: {
    type: String,
    trim: true,
    maxlength: 20
  },

  displayName: {
    type: String,
    trim: true,
    maxlength: 100
  },
  
  profileImageUrl: {
    type: String
  },

  // ============================================
  // SUBSCRIPTION & BILLING
  // ============================================
  plan: {
    type: String,
    enum: ['free', 'pro', 'ultra'],
    default: 'free'
  },
  
  // Stripe customer ID for payment management
  stripeCustomerId: {
    type: String,
    sparse: true
  },
  
  // Active Stripe subscription ID
  stripeSubscriptionId: {
    type: String
  },
  
  // Subscription status from Stripe
  subscriptionStatus: {
    type: String,
    // Stripe subscription statuses: https://stripe.com/docs/api/subscriptions/object#subscription_object-status
    // Also allow legacy/custom transitional values (e.g. "canceling") so login doesn't fail for old records.
    enum: [
      'active',
      'canceled',
      'canceling',
      'past_due',
      'trialing',
      'unpaid',
      'incomplete',
      'incomplete_expired',
      'paused',
      null
    ],
    default: null
  },
  
  // When the current billing period ends
  subscriptionEndsAt: {
    type: Date
  },

  // True when Stripe subscription is set to cancel at period end
  cancelAtPeriodEnd: {
    type: Boolean,
    default: false
  },

  // ============================================
  // USAGE TRACKING
  // ============================================
  // Daily usage counter (resets at midnight UTC)
  dailyUsageCount: {
    type: Number,
    default: 0
  },

  // Daily shuffle counter (separate from usage)
  dailyShuffleCount: {
    type: Number,
    default: 0
  },
  
  // Last date usage was counted (for resetting)
  lastUsageDate: {
    type: Date,
    default: Date.now
  },

  lastShuffleDate: {
    type: Date,
    default: Date.now
  },
  
  // Total lifetime analyses
  totalAnalysesCount: {
    type: Number,
    default: 0
  },

  // ============================================
  // ACCOUNT STATUS
  // ============================================
  isActive: {
    type: Boolean,
    default: true
  },
  
  isEmailVerified: {
    type: Boolean,
    default: false
  },
  
  lastLoginAt: {
    type: Date
  },

  // ============================================
  // PREFERENCES
  // ============================================
  preferences: {
    defaultCarouselSize: {
      type: Number,
      default: 5,
      min: 1,
      max: 10
    },
    preferredVibes: [{
      type: String
    }],
    notificationsEnabled: {
      type: Boolean,
      default: true
    }
  }
}, {
  timestamps: true // Adds createdAt and updatedAt
});

// ============================================
// INDEXES
// ============================================
userSchema.index({ socialId: 1, authProvider: 1 });

// ============================================
// VIRTUAL PROPERTIES
// ============================================

// Get plan limits based on subscription
userSchema.virtual('planLimits').get(function() {
  const limits = {
    free: { maxPhotos: 10, dailyLimit: 3, features: ['basic_analysis'] },
    pro: { maxPhotos: 30, dailyLimit: 10, features: ['basic_analysis', 'music_suggestions', 'advanced_captions'] },
    ultra: { maxPhotos: 50, dailyLimit: 20, features: ['basic_analysis', 'music_suggestions', 'advanced_captions', 'priority_processing', 'no_watermark'] }
  };
  return limits[this.plan] || limits.free;
});

// ============================================
// INSTANCE METHODS
// ============================================

/**
 * Reset daily counters when day changes
 */
userSchema.methods.resetDailyCountersIfNeeded = function() {
  const today = new Date().toDateString();
  const lastUsage = new Date(this.lastUsageDate).toDateString();
  const lastShuffle = new Date(this.lastShuffleDate).toDateString();

  if (today !== lastUsage) {
    this.dailyUsageCount = 0;
    this.lastUsageDate = new Date();
  }

  if (today !== lastShuffle) {
    this.dailyShuffleCount = 0;
    this.lastShuffleDate = new Date();
  }
};

/**
 * Check if user can perform analysis based on daily limit
 */
userSchema.methods.canPerformAnalysis = function() {
  this.resetDailyCountersIfNeeded();
  return this.dailyUsageCount < this.planLimits.dailyLimit;
};

/**
 * Increment usage counter
 */
userSchema.methods.incrementUsage = async function() {
  this.resetDailyCountersIfNeeded();
  this.dailyUsageCount += 1;
  this.lastUsageDate = new Date();
  this.totalAnalysesCount += 1;
  await this.save();
};

/**
 * Get remaining daily analyses
 */
userSchema.methods.getRemainingAnalyses = function() {
  this.resetDailyCountersIfNeeded();
  return Math.max(0, this.planLimits.dailyLimit - this.dailyUsageCount);
};

/**
 * Shuffle allowance: each creation grants one shuffle attempt (separate counter)
 */
userSchema.methods.getRemainingShuffles = function() {
  this.resetDailyCountersIfNeeded();
  return Math.max(0, this.dailyUsageCount - this.dailyShuffleCount);
};

userSchema.methods.incrementShuffleUsage = async function() {
  this.resetDailyCountersIfNeeded();
  this.dailyShuffleCount += 1;
  this.lastShuffleDate = new Date();
  await this.save();
};

// ============================================
// STATIC METHODS
// ============================================

/**
 * Find or create user by social login
 * Handles account linking if email already exists
 */
userSchema.statics.findOrCreateBySocial = async function(provider, socialId, email, displayName, profileImageUrl) {
  console.log(`[Auth] Attempting social login: provider=${provider}, email=${email}`);
  
  // First, try to find by socialId
  let user = await this.findOne({ socialId, authProvider: provider });
  
  if (user) {
    console.log(`[Auth] Found existing user by socialId: ${user._id}`);
    user.lastLoginAt = new Date();
    await user.save();
    return { user, isNewUser: false };
  }
  
  // If not found by socialId, check by email
  user = await this.findOne({ email: email.toLowerCase() });
  
  if (user) {
    console.log(`[Auth] Found existing user by email, linking ${provider} account: ${user._id}`);
    // Link the social account to existing user
    user.socialId = socialId;
    user.authProvider = provider;
    user.lastLoginAt = new Date();
    if (displayName && !user.displayName) user.displayName = displayName;
    if (profileImageUrl && !user.profileImageUrl) user.profileImageUrl = profileImageUrl;
    await user.save();
    return { user, isNewUser: false };
  }
  
  // Create new user
  console.log(`[Auth] Creating new user for ${provider} login`);
  user = await this.create({
    email: email.toLowerCase(),
    authProvider: provider,
    socialId,
    displayName,
    profileImageUrl,
    isEmailVerified: true, // Social logins are pre-verified
    lastLoginAt: new Date()
  });
  
  return { user, isNewUser: true };
};

// Ensure virtuals are included in JSON
userSchema.set('toJSON', { virtuals: true });
userSchema.set('toObject', { virtuals: true });

const User = mongoose.model('User', userSchema);

module.exports = User;
