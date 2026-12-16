import { createClient } from '@supabase/supabase-js';

function getSupabaseClient(accessToken = null) {
  const url = (process.env.SUPABASE_URL || '').trim();
  const key = (process.env.SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || '').trim();
  if (!url || !key) return null;

  const options = accessToken
    ? { global: { headers: { Authorization: `Bearer ${accessToken}` } } }
    : undefined;
  return createClient(url, key, options);
}

function extractBearerToken(req) {
  const auth = req.headers?.authorization || req.headers?.Authorization || '';
  if (typeof auth === 'string' && auth.toLowerCase().startsWith('bearer ')) {
    return auth.slice(7).trim();
  }
  return null;
}

export default async function handler(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  const token = extractBearerToken(req);
  const supabase = getSupabaseClient(token);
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

  if (path === '/api/submissions' || path === '/submissions') {
    if (!supabase) {
      return res.status(500).json({
        error: 'Missing SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY environment variables.',
      });
    }
    if (!token) {
      return res.status(401).json({
        error: 'Authentication required',
        message:
          'crop_submissions is protected by Supabase Row Level Security (RLS). View your submitted crops inside your logged-in AgriSetu Frontend dashboard, or send an Authorization: Bearer <supabase_access_token> header.',
      });
    }
    const { data, error } = await supabase
      .from('crop_submissions')
      .select('id, crop_type, quantity_kg, expected_price_per_kg, approved_price_per_kg, total_amount, status, quality_grade, created_at, centre:procurement_centres(id, name, district, state)')
      .order('created_at', { ascending: false });

    if (error) {
      return res.status(500).json({ error: error.message });
    }
    return res.status(200).json({ submissions: data || [] });
  }

  if (path === '/api/transactions' || path === '/transactions') {
    if (!supabase) {
      return res.status(500).json({
        error: 'Missing SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY environment variables.',
      });
    }
    if (!token) {
      return res.status(401).json({
        error: 'Authentication required',
        message:
          'transactions is protected by Supabase Row Level Security (RLS). Pass an Authorization: Bearer <supabase_access_token> header to query your payouts.',
      });
    }
    const { data, error } = await supabase
      .from('transactions')
      .select('id, submission_id, amount, status, reference_no, paid_at, created_at')
      .order('created_at', { ascending: false });

    if (error) {
      return res.status(500).json({ error: error.message });
    }
    return res.status(200).json({ transactions: data || [] });
  }

  return res.status(200).json({
    status: 'ok',
    service: 'AgriSetu Backend API',
    supabaseConfigured: Boolean(supabase),
    endpoints: ['/api/health', '/api/centres', '/api/submissions', '/api/transactions'],
    note: 'Crop submissions and transactions are protected by Supabase RLS and are visible inside the authenticated AgriSetu Frontend dashboard (or via Bearer token).',
  });
}
