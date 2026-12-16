import { createClient } from '@supabase/supabase-js';

function getSupabaseClient() {
  const url = (process.env.SUPABASE_URL || '').trim();
  const key = (process.env.SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || '').trim();
  if (!url || !key) return null;
  return createClient(url, key);
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  const supabase = getSupabaseClient();
  const path = (req.url || '/').split('?')[0];

  if (path === '/api/centres' || path === '/centres') {
    if (!supabase) {
      return res.status(500).json({
        error: 'Missing SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY environment variables.',
      });
    }
    const { data, error } = await supabase
      .from('procurement_centres')
      .select('id, name, location, district, state, capacity_kg, accepted_crops, is_active')
      .eq('is_active', true)
      .order('name');

    if (error) {
      return res.status(500).json({ error: error.message });
    }
    return res.status(200).json({ centres: data || [] });
  }

  return res.status(200).json({
    status: 'ok',
    service: 'AgriSetu Backend API',
    supabaseConfigured: Boolean(supabase),
    endpoints: ['/api/health', '/api/centres'],
  });
}
