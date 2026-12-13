const mongoose = require('mongoose');

/**
 * SavedSession Schema for CREATO
 * Stores the final curated result of an analysis session
 */

// Sub-schema for individual analyzed images
const analyzedImageSchema = new mongoose.Schema({
  // Original index in the uploaded batch
  originalIndex: {
    type: Number,
    required: true
  },
  
  // Aesthetic score (0-100)
  score: {
    type: Number,
    required: true,
    min: 0,
    max: 100
  },
  
  // Position in the final carousel (1-based)
  carouselPosition: {
    type: Number
  },
  
  // Image data stored as Base64
  imageData: {
    type: String,
    required: true
  },
  
  // Image metadata
  mimeType: {
    type: String,
    default: 'image/jpeg'
  },
  
  // AI-generated tags for this image
  tags: [{
    type: String
  }],
  
  // Individual analysis breakdown
  analysis: {
    lighting: { type: Number, min: 0, max: 100 },
    composition: { type: Number, min: 0, max: 100 },
    socialAppeal: { type: Number, min: 0, max: 100 },
    colorHarmony: { type: Number, min: 0, max: 100 },
    subjectClarity: { type: Number, min: 0, max: 100 }
  },
  
  // AI reasoning for the score
  reasoning: {
    type: String
  }
}, { _id: false });

// Sub-schema for song recommendations

// Sub-schema for lightweight image set items (no base64 payload)
const imageSetItemSchema = new mongoose.Schema({
  originalIndex: { type: Number, required: true },
  score: { type: Number, default: 0 },
  tags: [{ type: String }],
  reasoning: { type: String }
}, { _id: false });

const songSchema = new mongoose.Schema({
  spotifyId: {
    type: String,
    required: true
  },
  name: {
    type: String,
    required: true
  },
  artist: {
    type: String,
    required: true
  },
  albumArt: {
    type: String
  },
  previewUrl: {
    type: String
  },
  spotifyUrl: {
    type: String
  },
  durationMs: {
    type: Number
  },
  // Why this song matches the vibe
  matchReason: {
    type: String
  }
}, { _id: false });

// Main SavedSession schema
const savedSessionSchema = new mongoose.Schema({
  // ============================================
  // OWNERSHIP
  // ============================================
  userId: {
    type: mongoose.Schema.Types.ObjectId,
    ref: 'User',
    required: true,
    index: true
  },

  // ============================================
  // SESSION METADATA
  // ============================================
  // User-provided or auto-generated title
  title: {
    type: String,
    default: function() {
      return `Session ${new Date().toLocaleDateString()}`;
    },
    maxlength: 200
  },
  
  // Processing status
  status: {
    type: String,
    enum: ['processing', 'completed', 'failed'],
    default: 'processing'
  },

  // Client-provided id to allow progress polling while the main request is in-flight.
  // iOS sends a UUID string; scoped by userId.
  clientSessionId: {
    type: String,
    index: true
  },

  // Lightweight progress fields (safe to poll)
  progressStage: {
    type: String
  },
  progressMessage: {
    type: String
  },
  progressPercent: {
    type: Number,
    min: 0,
    max: 1
  },
  progressUpdatedAt: {
    type: Date
  },

  // ============================================
  // INPUT STATISTICS
  // ============================================
  totalImagesUploaded: {
    type: Number,
    required: true
  },
  
  imagesSelected: {
    type: Number
  },

  // ============================================
  // SELECTED IMAGES (The curated result)
  // ============================================
  selectedImages: [analyzedImageSchema],


  // ============================================
  // VARIATION SETS (3 distinct options)
  // ============================================
  imageSets: {
    perfectMatch: [imageSetItemSchema],
    creativeMix: [imageSetItemSchema],
    storySequence: [imageSetItemSchema]
  },

  // Variation-specific captions (optional)
  captionSets: {
    perfectMatch: { type: String },
    creativeMix: { type: String },
    storySequence: { type: String }
  },

  // Variation-specific songs (optional)
  songSets: {
    perfectMatch: [songSchema],
    creativeMix: [songSchema],
    storySequence: [songSchema]
  },


  // ============================================
  // AI-GENERATED CONTENT
  // ============================================
  // Overall vibe/mood detected
  vibe: {
    primary: {
      type: String // e.g., "Adventurous", "Cozy", "Romantic"
    },
    secondary: {
      type: String // e.g., "Energetic", "Nostalgic"
    },
    keywords: [{
      type: String
    }],
    colorPalette: [{
      type: String // Hex colors from images
    }]
  },
  
  // Single AI-generated caption (punchy, 1-2 sentences + emojis)
  caption: {
    type: String,
    maxlength: 300
  },
  
  // Suggested hashtags (separate from caption)
  hashtags: [{
    type: String
  }],

  // ============================================
  // MUSIC RECOMMENDATIONS
  // ============================================
  songs: [songSchema],
  
  // Spotify search parameters used
  musicSearchParams: {
    genres: [{ type: String }],
    mood: { type: String },
    energy: { type: Number, min: 0, max: 1 },
    tempo: { type: String } // "slow", "medium", "fast"
  },

  // ============================================
  // CAROUSEL SUGGESTIONS
  // ============================================
  carouselOrder: {
    // Recommended order of images for storytelling
    suggestedOrder: [{
      type: Number // Indices into selectedImages array
    }],
    // Explanation of the ordering logic
    orderingRationale: {
      type: String
    }
  },

  // ============================================
  // PROCESSING DETAILS
  // ============================================
  processingDetails: {
    // Total processing time in ms
    processingTimeMs: {
      type: Number
    },
    // Number of batches processed
    batchCount: {
      type: Number
    },
    // OpenAI model used
    modelUsed: {
      type: String
    },
    // Any errors during processing
    errors: [{
      batch: Number,
      message: String,
      timestamp: Date
    }]
  },

  // ============================================
  // USER ACTIONS
  // ============================================
  // Has user marked this as favorite
  isFavorite: {
    type: Boolean,
    default: false
  },
  
  // Has user shared this session
  isShared: {
    type: Boolean,
    default: false
  },
  
  // Share link if shared
  shareLink: {
    type: String
  },
  
  // User's final chosen caption (from options)
  chosenCaption: {
    type: String
  },
  
  // User's final chosen song
  chosenSongId: {
    type: String
  }
}, {
  timestamps: true
});

// ============================================
// INDEXES
// ============================================
savedSessionSchema.index({ userId: 1, createdAt: -1 });
savedSessionSchema.index({ userId: 1, isFavorite: 1 });
savedSessionSchema.index({ shareLink: 1 }, { sparse: true });
savedSessionSchema.index({ userId: 1, clientSessionId: 1 }, { sparse: true });

// ============================================
// VIRTUAL PROPERTIES
// ============================================

// Get a preview thumbnail (first image)
savedSessionSchema.virtual('thumbnailPreview').get(function() {
  if (this.selectedImages && this.selectedImages.length > 0) {
    return this.selectedImages[0].imageData;
  }
  return null;
});

// Get average score of selected images
savedSessionSchema.virtual('averageScore').get(function() {
  if (!this.selectedImages || this.selectedImages.length === 0) return 0;
  const sum = this.selectedImages.reduce((acc, img) => acc + img.score, 0);
  return Math.round(sum / this.selectedImages.length);
});

// ============================================
// INSTANCE METHODS
// ============================================

/**
 * Generate a shareable link
 */
savedSessionSchema.methods.generateShareLink = async function() {
  const { v4: uuidv4 } = require('uuid');
  this.shareLink = uuidv4();
  this.isShared = true;
  await this.save();
  return this.shareLink;
};

/**
 * Get summary for API response (without full image data)
 */
savedSessionSchema.methods.getSummary = function() {
  return {
    id: this._id,
    title: this.title,
    status: this.status,
    totalImagesUploaded: this.totalImagesUploaded,
    imagesSelected: this.imagesSelected,
    vibe: this.vibe,
    averageScore: this.averageScore,
    songCount: this.songs?.length || 0,
    isFavorite: this.isFavorite,
    createdAt: this.createdAt
  };
};

// ============================================
// STATIC METHODS
// ============================================

/**
 * Get user's recent sessions
 */
savedSessionSchema.statics.getRecentByUser = async function(userId, limit = 10) {
  return this.find({ userId, status: 'completed' })
    .sort({ createdAt: -1 })
    .limit(limit)
    .select('-selectedImages.imageData'); // Exclude heavy image data
};

/**
 * Get user's favorite sessions
 */
savedSessionSchema.statics.getFavoritesByUser = async function(userId) {
  return this.find({ userId, isFavorite: true, status: 'completed' })
    .sort({ createdAt: -1 })
    .select('-selectedImages.imageData');
};

/**
 * Find by share link
 */
savedSessionSchema.statics.findByShareLink = async function(shareLink) {
  return this.findOne({ shareLink, isShared: true, status: 'completed' });
};

// Ensure virtuals are included in JSON
savedSessionSchema.set('toJSON', { virtuals: true });
savedSessionSchema.set('toObject', { virtuals: true });

const SavedSession = mongoose.model('SavedSession', savedSessionSchema);

module.exports = SavedSession;
