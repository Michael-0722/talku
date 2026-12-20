// Supabase Edge Function: notify-call
// Deploy with: supabase functions deploy notify-call
//
// Required secrets (Supabase Dashboard -> Edge Functions -> Secrets):
//   FCM_PROJECT_ID     Your Firebase project ID
//   FCM_ACCESS_TOKEN   Short-lived OAuth2 access token (or mint from service account)

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

interface NotifyCallBody {
  call_id: string;
  caller_id: string;
  caller_name: string;
  callee_id: string;
  call_type: 'audio' | 'video';
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    const body = (await req.json()) as NotifyCallBody;
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    const fcmProjectId = Deno.env.get('FCM_PROJECT_ID') ?? '';
    const fcmAccessToken = Deno.env.get('FCM_ACCESS_TOKEN') ?? '';

    if (!supabaseUrl || !serviceRoleKey) {
      return new Response(
        JSON.stringify({ error: 'Missing Supabase server credentials' }),
        { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    const supabase = createClient(supabaseUrl, serviceRoleKey);

    // Look up the callee's FCM token from public.profiles
    const { data: profile, error } = await supabase
      .from('profiles')
      .select('fcm_token')
      .eq('id', body.callee_id)
      .maybeSingle();

    if (error || !profile?.fcm_token) {
      return new Response(
        JSON.stringify({ error: 'Callee has no registered fcm_token' }),
        { status: 404, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    if (!fcmProjectId || !fcmAccessToken) {
      return new Response(
        JSON.stringify({
          error: 'FCM_PROJECT_ID or FCM_ACCESS_TOKEN secret is not configured',
        }),
        { status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
      );
    }

    // Send high-priority data-only FCM v1 push to wake Android/iOS CallKit
    const fcmResponse = await fetch(
      `https://fcm.googleapis.com/v1/projects/${fcmProjectId}/messages:send`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${fcmAccessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token: profile.fcm_token,
            android: {
              priority: 'HIGH',
              ttl: '45s',
            },
            apns: {
              headers: {
                'apns-priority': '10',
                'apns-push-type': 'voip',
              },
              payload: {
                aps: {
                  'content-available': 1,
                },
              },
            },
            data: {
              type: 'incoming_call',
              call_id: body.call_id,
              caller_id: body.caller_id,
              caller_name: body.caller_name,
              call_type: body.call_type,
            },
          },
        }),
      },
    );

    const result = await fcmResponse.json();
    return new Response(JSON.stringify({ ok: fcmResponse.ok, result }), {
      status: fcmResponse.ok ? 200 : 502,
      headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  } catch (err) {
    return new Response(
      JSON.stringify({ error: String(err) }),
      { status: 400, headers: { ...corsHeaders, 'Content-Type': 'application/json' } },
    );
  }
});
