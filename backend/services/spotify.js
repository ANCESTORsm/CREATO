const axios = require('axios');

/**
 * Spotify Service for CREATO
 * Handles music recommendations using Spotify Web API
 */

// Token cache
let spotifyToken = null;
let tokenExpiresAt = null;
let recommendationsSupported = true;

/**
 * Get Spotify access token using Client Credentials flow
 */
const getAccessToken = async () => {
  // Return cached token if still valid
  if (spotifyToken && tokenExpiresAt && Date.now() < tokenExpiresAt) {
    return spotifyToken;
  }
  
  console.log('[Spotify] 🔑 Requesting new access token...');
  
  const clientId = process.env.SPOTIFY_CLIENT_ID;
  const clientSecret = process.env.SPOTIFY_CLIENT_SECRET;
  
  if (!clientId || !clientSecret) {
    throw new Error('Spotify credentials not configured');
  }
  
  try {
    const response = await axios.post(
      'https://accounts.spotify.com/api/token',
      new URLSearchParams({ grant_type: 'client_credentials' }),
      {
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Authorization': 'Basic ' + Buffer.from(`${clientId}:${clientSecret}`).toString('base64')
        }
      }
    );
    
    spotifyToken = response.data.access_token;
    // Set expiry 5 minutes before actual expiry for safety
    tokenExpiresAt = Date.now() + (response.data.expires_in - 300) * 1000;
    
    console.log('[Spotify] ✅ Access token obtained');
    return spotifyToken;
    
  } catch (error) {
    console.error('[Spotify] ❌ Token error:', error.response?.data || error.message);
    throw new Error('Failed to authenticate with Spotify');
  }
};

/**
 * Search for tracks based on mood and vibe
 * @param {Object} params - Search parameters
 * @returns {Array} Array of track recommendations
 */
const searchTracks = async (params) => {
  const { genres, mood, energy, tempo, limit = 5 } = params;
  
  console.log('[Spotify] 🎵 Searching tracks...');
  console.log(`[Spotify] Params: genres=${genres?.join(',')}, mood=${mood}, energy=${energy}, tempo=${tempo}`);
  
  const token = await getAccessToken();
  
  try {
    const normalize = (s) => (s || '').toString().trim();
    const uniqById = (items) => {
      const seen = new Set();
      return (items || []).filter((t) => {
        const id = t?.id;
        if (!id) return false;
        if (seen.has(id)) return false;
        seen.add(id);
        return true;
      });
    };

    // First, try Spotify's recommendations endpoint (may be unavailable for some apps/regions).
    let tracks = [];
    if (recommendationsSupported) {
      tracks = await getRecommendations(token, genres, energy, tempo, Math.max(limit, 10));
    }

    // If recommendations fail, fall back to multiple searches for better variety.
    if (!tracks || tracks.length === 0) {
      if (recommendationsSupported) {
        console.log('[Spotify] ⚠️ Recommendations empty, falling back to search');
      }

      const cleanedGenres = Array.isArray(genres) ? genres.filter(Boolean).slice(0, 3) : [];
      const moodTerm = normalize(mood);

      const queries = [
        normalize([moodTerm, cleanedGenres[0]].filter(Boolean).join(' ')),
        normalize([moodTerm, cleanedGenres[1]].filter(Boolean).join(' ')),
        normalize([moodTerm, cleanedGenres[2]].filter(Boolean).join(' ')),
        normalize(moodTerm),
        normalize(cleanedGenres[0]),
        normalize(cleanedGenres.slice(0, 2).join(' ')),
        'chill vibes'
      ].filter((q) => q && q.length >= 3);

      const perQuery = Math.max(5, Math.ceil(limit / 2));
      const results = [];
      for (const q of queries) {
        const found = await searchTracksDirectly(token, q, perQuery);
        results.push(...(found || []));
        if (results.length >= 50) break;
      }

      tracks = uniqById(results).slice(0, Math.max(limit, 10));
    }
    
    tracks = Array.isArray(tracks) ? tracks : [];
    console.log(`[Spotify] ✅ Found ${tracks.length} tracks`);
    
    return tracks.slice(0, limit).map(track => ({
      spotifyId: track.id,
      name: track.name,
      artist: track.artists.map(a => a.name).join(', '),
      albumArt: track.album?.images?.[0]?.url || null,
      previewUrl: track.preview_url,
      spotifyUrl: track.external_urls?.spotify,
      durationMs: track.duration_ms,
      popularity: track.popularity
    }));
    
  } catch (error) {
    console.error('[Spotify] ❌ Search error:', error.response?.data || error.message);
    throw error;
  }
};

/**
 * Get recommendations using Spotify's recommendation endpoint
 */
const getRecommendations = async (token, genres, energy, tempo, limit) => {
  if (!recommendationsSupported) return [];
  // Valid Spotify genre seeds (subset of available)
  const validGenres = [
    'acoustic', 'afrobeat', 'alt-rock', 'alternative', 'ambient',
    'blues', 'chill', 'classical', 'club', 'country',
    'dance', 'deep-house', 'disco', 'drum-and-bass', 'dubstep',
    'edm', 'electro', 'electronic', 'emo', 'folk',
    'funk', 'garage', 'gospel', 'goth', 'grunge',
    'happy', 'hard-rock', 'hardcore', 'hip-hop', 'house',
    'indie', 'indie-pop', 'industrial', 'jazz', 'k-pop',
    'latin', 'lo-fi', 'metal', 'new-age', 'opera',
    'party', 'piano', 'pop', 'pop-film', 'punk',
    'r-n-b', 'reggae', 'reggaeton', 'rock', 'romance',
    'sad', 'salsa', 'samba', 'singer-songwriter', 'sleep',
    'soul', 'soundtracks', 'study', 'summer', 'synth-pop',
    'tango', 'techno', 'trance', 'trip-hop', 'work-out'
  ];
  
  // Filter to valid genres only
  let seedGenres = (genres || ['pop', 'chill'])
    .map(g => g.toLowerCase().replace(/ /g, '-'))
    .filter(g => validGenres.includes(g))
    .slice(0, 5);
  
  // Fallback if no valid genres
  if (seedGenres.length === 0) {
    seedGenres = ['pop', 'indie'];
  }
  
  // Build recommendation params
  const params = new URLSearchParams({
    seed_genres: seedGenres.join(','),
    limit: limit.toString()
  });

  // Market helps Spotify return region-available tracks (client-credentials doesn't have a user market).
  // Default to US; you can override via SPOTIFY_MARKET=TR etc.
  const market = (process.env.SPOTIFY_MARKET || 'US').toString().trim().toUpperCase();
  if (market) {
    params.append('market', market);
  }
  
  // Add target energy if provided
  if (typeof energy === 'number' && energy >= 0 && energy <= 1) {
    params.append('target_energy', energy.toString());
  }
  
  // Add tempo target based on description
  if (tempo) {
    const tempoMap = {
      'slow': 80,
      'medium': 110,
      'fast': 140
    };
    if (tempoMap[tempo]) {
      params.append('target_tempo', tempoMap[tempo].toString());
    }
  }
  
  try {
    const url = `https://api.spotify.com/v1/recommendations?${params.toString()}`;
    const response = await axios.get(url, {
      headers: { 'Authorization': `Bearer ${token}` }
    });
    
    return response.data.tracks || [];
    
  } catch (error) {
    const status = error.response?.status;
    const body = error.response?.data;
    const message = body?.error?.message || error.message;
    if (status === 404) {
      console.log('[Spotify] ℹ️ Recommendations endpoint unavailable (404). Using search fallback.');
      recommendationsSupported = false;
    } else {
      console.error('[Spotify] ⚠️ Recommendations failed:', status || '-', message);
    }
    return [];
  }
};

/**
 * Search tracks directly as fallback
 */
const searchTracksDirectly = async (token, query, limit) => {
  const response = await axios.get(
    'https://api.spotify.com/v1/search',
    {
      params: {
        q: query,
        type: 'track',
        limit
      },
      headers: { 'Authorization': `Bearer ${token}` }
    }
  );
  
  return response.data.tracks?.items || [];
};

/**
 * Get tracks by specific Spotify IDs
 */
const getTracksById = async (trackIds) => {
  if (!trackIds || trackIds.length === 0) return [];
  
  const token = await getAccessToken();
  
  try {
    const response = await axios.get(
      'https://api.spotify.com/v1/tracks',
      {
        params: { ids: trackIds.join(',') },
        headers: { 'Authorization': `Bearer ${token}` }
      }
    );
    
    return response.data.tracks.map(track => ({
      spotifyId: track.id,
      name: track.name,
      artist: track.artists.map(a => a.name).join(', '),
      albumArt: track.album?.images?.[0]?.url,
      previewUrl: track.preview_url,
      spotifyUrl: track.external_urls?.spotify,
      durationMs: track.duration_ms
    }));
    
  } catch (error) {
    console.error('[Spotify] ❌ Get tracks error:', error.message);
    throw error;
  }
};

/**
 * Get audio features for mood analysis
 */
const getAudioFeatures = async (trackId) => {
  const token = await getAccessToken();
  
  try {
    const response = await axios.get(
      `https://api.spotify.com/v1/audio-features/${trackId}`,
      {
        headers: { 'Authorization': `Bearer ${token}` }
      }
    );
    
    return {
      energy: response.data.energy,
      valence: response.data.valence, // Musical positivity
      danceability: response.data.danceability,
      tempo: response.data.tempo,
      acousticness: response.data.acousticness
    };
    
  } catch (error) {
    console.error('[Spotify] ❌ Audio features error:', error.message);
    return null;
  }
};

/**
 * Get music recommendations based on vibe analysis
 * @param {Object} vibeData - Vibe analysis from OpenAI
 * @returns {Array} Recommended tracks
 */
const getVibeBasedRecommendations = async (vibeData) => {
  console.log('\n[Spotify] 🎧 Getting vibe-based recommendations...');
  
  const { musicParams, limit = 5 } = vibeData;
  
  if (!musicParams) {
    console.log('[Spotify] ⚠️ No music params provided, using defaults');
    return searchTracks({
      genres: ['pop', 'indie'],
      mood: 'chill',
      energy: 0.5,
      tempo: 'medium',
      limit
    });
  }
  
  return searchTracks({
    genres: musicParams.genres || ['pop'],
    mood: musicParams.mood || 'chill',
    energy: musicParams.energy || 0.5,
    tempo: musicParams.tempo || 'medium',
    limit
  });
};

/**
 * Map vibe keywords to Spotify genres
 */
const mapVibeToGenres = (vibeKeywords) => {
  const vibeToGenreMap = {
    // Moods
    'happy': ['happy', 'pop', 'dance'],
    'sad': ['sad', 'acoustic', 'piano'],
    'romantic': ['romance', 'r-n-b', 'soul'],
    'energetic': ['dance', 'edm', 'workout'],
    'chill': ['chill', 'lo-fi', 'ambient'],
    'nostalgic': ['indie', 'acoustic', 'folk'],
    'adventurous': ['indie-pop', 'alternative', 'rock'],
    'moody': ['indie', 'alternative', 'ambient'],
    'upbeat': ['pop', 'dance', 'happy'],
    'peaceful': ['ambient', 'classical', 'sleep'],
    'party': ['party', 'dance', 'edm'],
    'summer': ['summer', 'tropical', 'reggaeton'],
    'cozy': ['acoustic', 'folk', 'singer-songwriter'],
    
    // Themes
    'travel': ['indie-pop', 'world-music', 'folk'],
    'urban': ['hip-hop', 'r-n-b', 'electronic'],
    'nature': ['folk', 'ambient', 'acoustic'],
    'night': ['deep-house', 'electronic', 'chill'],
    'sunset': ['chill', 'indie', 'lo-fi'],
    'beach': ['reggae', 'summer', 'tropical'],
    'city': ['electronic', 'indie', 'hip-hop'],
    'vintage': ['jazz', 'soul', 'blues']
  };
  
  const genres = new Set();
  
  for (const keyword of vibeKeywords) {
    const lowerKeyword = keyword.toLowerCase();
    const mappedGenres = vibeToGenreMap[lowerKeyword];
    if (mappedGenres) {
      mappedGenres.forEach(g => genres.add(g));
    }
  }
  
  // Return unique genres, max 5
  return [...genres].slice(0, 5);
};



/**
 * Search a single track by a free-form query string.
 * Used to turn OpenAI song suggestions into real Spotify track objects.
 */
const searchTrackByQuery = async (query, limit = 1) => {
  if (!query) return [];
  const token = await getAccessToken();

  try {
    const response = await axios.get('https://api.spotify.com/v1/search', {
      headers: { Authorization: `Bearer ${token}` },
      params: { q: query, type: 'track', limit }
    });

    const items = response.data?.tracks?.items || [];
    return items.map(track => ({
      spotifyId: track.id,
      name: track.name,
      artist: track.artists?.map(a => a.name).join(', ') || '',
      albumArt: track.album?.images?.[0]?.url || null,
      previewUrl: track.preview_url || null,
      spotifyUrl: track.external_urls?.spotify || null
    }));
  } catch (error) {
    console.error('[Spotify] ❌ searchTrackByQuery error:', error.response?.data?.error?.message || error.message);
    return [];
  }
};

/**
 * Resolve OpenAI musicSuggestions into per-variation Spotify tracks.
 * Ensures we don't return the same track across different variations when possible.
 */
const resolveMusicSuggestions = async (musicSuggestions, perVariation = 3) => {
  const result = { perfectMatch: [], creativeMix: [], storySequence: [] };
  if (!musicSuggestions) return result;

  const usedIds = new Set();

  const keys = ['perfectMatch', 'creativeMix', 'storySequence'];
  for (const key of keys) {
    const suggestions = Array.isArray(musicSuggestions[key]) ? musicSuggestions[key] : [];
    for (const s of suggestions) {
      if (result[key].length >= perVariation) break;

      const query = s.searchQuery || `${s.title || ''} ${s.artist || ''}`.trim();
      const matches = await searchTrackByQuery(query, 3);

      const pick = matches.find(t => t.spotifyId && !usedIds.has(t.spotifyId));
      if (pick) {
        usedIds.add(pick.spotifyId);
        result[key].push(pick);
      }
    }

    // fallback if we couldn't fill
    if (result[key].length < perVariation) {
      const fallback = await searchTrackByQuery('chill vibes', perVariation);
      for (const t of fallback) {
        if (result[key].length >= perVariation) break;
        if (t.spotifyId && !usedIds.has(t.spotifyId)) {
          usedIds.add(t.spotifyId);
          result[key].push(t);
        }
      }
    }
  }

  return result;
};

module.exports = {
  getAccessToken,
  searchTracks,
  getTracksById,
  getAudioFeatures,
  getVibeBasedRecommendations,
  mapVibeToGenres,
  searchTrackByQuery,
  resolveMusicSuggestions
};
