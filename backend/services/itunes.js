const axios = require('axios');

/**
 * iTunes Search Service for CREATO
 * Replaces Spotify — uses the free iTunes Search API as the music catalog layer.
 * GPT remains the taste engine; iTunes validates/resolves real tracks.
 */

const ITUNES_SEARCH_URL = 'https://itunes.apple.com/search';
const ITUNES_COUNTRY = (process.env.ITUNES_COUNTRY || 'US').trim().toUpperCase();

/**
 * Search tracks on iTunes by a free-form query.
 */
const searchTrackByQuery = async (query, limit = 3) => {
  if (!query || !query.trim()) return [];

  try {
    const response = await axios.get(ITUNES_SEARCH_URL, {
      params: {
        term: query.trim(),
        media: 'music',
        entity: 'song',
        limit,
        country: ITUNES_COUNTRY
      },
      timeout: 8000
    });

    const results = response.data?.results || [];
    return results.map(track => ({
      trackId: String(track.trackId),
      name: track.trackName || '',
      artist: track.artistName || '',
      albumArt: (track.artworkUrl100 || '').replace('100x100', '600x600'),
      previewUrl: track.previewUrl || null,
      externalUrl: track.trackViewUrl || null,
      durationMs: track.trackTimeMillis || null
    }));
  } catch (error) {
    console.error('[iTunes] searchTrackByQuery error:', error.message);
    return [];
  }
};

/**
 * Search tracks based on mood/vibe parameters (genre, mood keywords).
 */
const searchTracks = async (params) => {
  const { genres, mood, limit = 5 } = params;

  console.log('[iTunes] Searching tracks...');
  console.log(`[iTunes] Params: genres=${genres?.join(',')}, mood=${mood}`);

  const cleanedGenres = Array.isArray(genres) ? genres.filter(Boolean).slice(0, 3) : [];
  const moodTerm = (mood || '').toString().trim();

  const queries = [
    [moodTerm, cleanedGenres[0]].filter(Boolean).join(' '),
    [moodTerm, cleanedGenres[1]].filter(Boolean).join(' '),
    [moodTerm, cleanedGenres[2]].filter(Boolean).join(' '),
    moodTerm,
    cleanedGenres[0],
    cleanedGenres.slice(0, 2).join(' '),
    'chill vibes'
  ].filter(q => q && q.trim().length >= 3);

  const seen = new Set();
  const uniq = (items) =>
    items.filter(t => {
      if (!t?.trackId || seen.has(t.trackId)) return false;
      seen.add(t.trackId);
      return true;
    });

  let tracks = [];
  for (const q of queries) {
    const found = await searchTrackByQuery(q, 5);
    tracks.push(...found);
    tracks = uniq(tracks);
    if (tracks.length >= limit * 2) break;
  }

  console.log(`[iTunes] Found ${tracks.length} tracks`);
  return tracks.slice(0, limit);
};

/**
 * Get vibe-based recommendations (drop-in replacement for Spotify version).
 */
const getVibeBasedRecommendations = async (vibeData) => {
  console.log('\n[iTunes] Getting vibe-based recommendations...');

  const { musicParams, limit = 5 } = vibeData;

  if (!musicParams) {
    return searchTracks({ genres: ['pop', 'indie'], mood: 'chill', limit });
  }

  return searchTracks({
    genres: musicParams.genres || ['pop'],
    mood: musicParams.mood || 'chill',
    limit
  });
};

/**
 * Resolve OpenAI musicSuggestions into per-variation iTunes tracks.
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

      const pick = matches.find(t => t.trackId && !usedIds.has(t.trackId));
      if (pick) {
        usedIds.add(pick.trackId);
        result[key].push(pick);
      }
    }

    if (result[key].length < perVariation) {
      const fallback = await searchTrackByQuery('chill vibes', perVariation);
      for (const t of fallback) {
        if (result[key].length >= perVariation) break;
        if (t.trackId && !usedIds.has(t.trackId)) {
          usedIds.add(t.trackId);
          result[key].push(t);
        }
      }
    }
  }

  return result;
};

module.exports = {
  searchTracks,
  searchTrackByQuery,
  getVibeBasedRecommendations,
  resolveMusicSuggestions
};
