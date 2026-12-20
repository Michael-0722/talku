import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:talku/core/theme/talku_colors.dart';
import 'package:talku/features/calls/data/call_repository.dart';
import 'package:talku/features/calls/data/signaling_service.dart';
import 'package:talku/features/calls/data/webrtc_service.dart';
import 'package:talku/services/push_callkit_service.dart';
import 'package:talku/services/supabase_service.dart';

/// Active 1-on-1 Audio & Video Call screen (always Midnight Pine dark).
/// Uses `flutter_webrtc` + Supabase Realtime Broadcast when configured.
class CallScreen extends StatefulWidget {
  const CallScreen({
    super.key,
    required this.partnerName,
    required this.isVideo,
    this.partnerId,
    this.isCaller = true,
    this.callId,
  });

  final String partnerName;
  final bool isVideo;
  final String? partnerId;
  final bool isCaller;
  final String? callId;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final _callRepo = CallRepository();
  final _signaling = SignalingService();
  final _webrtc = WebRtcService();

  late bool _isVideoEnabled = widget.isVideo;
  late bool _isSpeaker = widget.isVideo;
  bool _isMuted = false;
  bool _isFrontCamera = true;
  bool _remoteHasVideo = false;
  String? _activeCallId;
  RealtimeChannel? _callStatusChannel;
  String _statusText = 'Connected · HD Audio';
  int _elapsedSeconds = 0;
  Timer? _timer;
  Timer? _ringTimeoutTimer;
  Timer? _acceptRetryTimer;
  bool _offerSent = false;
  bool _offerReceived = false;
  Offset _pipOffset = const Offset(16, 84);

  bool get _isLive => SupabaseService.isReady && widget.partnerId != null;

  @override
  void initState() {
    super.initState();
    _activeCallId = widget.callId;
    if (_isLive) {
      _statusText = widget.isCaller ? 'Calling...' : 'Connecting...';
      _startLiveCall();
    } else {
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSeconds++);
    });
  }

  Future<void> _startLiveCall() async {
    final partnerId = widget.partnerId!;

    _webrtc.onIceCandidate = (candidate) {
      _signaling.send('ice-candidate', {
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    _webrtc.onRemoteStream = () {
      if (!mounted) return;
      setState(() {
        _remoteHasVideo = true;
        _statusText = widget.isVideo ? 'Connected · Video' : 'Connected · HD Audio';
      });
      _startTimer();
    };

    _webrtc.onConnectionState = (state) {
      if (!mounted) return;
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        _markConnected();
      } else if (state ==
          RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        setState(() => _statusText = 'Reconnecting...');
        _webrtc.restartIce();
      }
    };

    _webrtc.onIceConnectionState = (state) {
      if (!mounted) return;
      if (state == RTCIceConnectionState.RTCIceConnectionStateConnected ||
          state == RTCIceConnectionState.RTCIceConnectionStateCompleted) {
        _markConnected();
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateChecking) {
        setState(() => _statusText = 'Connecting media...');
      } else if (state == RTCIceConnectionState.RTCIceConnectionStateFailed) {
        setState(() => _statusText = 'Connection failed — retrying...');
        _webrtc.restartIce();
      } else if (state ==
          RTCIceConnectionState.RTCIceConnectionStateDisconnected) {
        setState(() => _statusText = 'Reconnecting...');
        _webrtc.restartIce();
      }
    };

    try {
      await _webrtc.initialize(isVideo: widget.isVideo);
      await _signaling.join(
        partnerId: partnerId,
        onSignal: _handleSignal,
      );

      if (widget.isCaller) {
        _activeCallId ??= await _callRepo.createCall(
          calleeId: partnerId,
          isVideo: widget.isVideo,
        );
        if (_activeCallId != null) {
          _callStatusChannel = _callRepo.subscribeCallStatus(
            callId: _activeCallId!,
            onStatusChanged: (status) {
              if (!mounted) return;
              if (status == 'active' && !_offerSent) {
                _sendOffer();
              } else if (status == 'declined' ||
                  status == 'ended' ||
                  status == 'missed') {
                Navigator.of(context).pop(_formattedDuration);
              }
            },
          );
          final myUser = SupabaseService.client.auth.currentUser;
          final myName =
              (myUser?.userMetadata?['display_name'] as String?) ?? 'Talku User';
          await PushCallkitService.notifyIncomingCall(
            callId: _activeCallId!,
            calleeId: partnerId,
            callerName: myName,
            isVideo: widget.isVideo,
          );
          _ringTimeoutTimer?.cancel();
          _ringTimeoutTimer = Timer(const Duration(seconds: 45), () async {
            if (!mounted || _elapsedSeconds > 0) return;
            await _signaling.send('hangup', {'call_id': _activeCallId});
            if (_activeCallId != null) {
              await _callRepo.updateCallStatus(
                callId: _activeCallId!,
                status: 'missed',
              );
            }
            if (mounted) Navigator.of(context).pop('Missed');
          });
        }
        // Wait for callee's `call-accepted` signal before creating/sending offer.
      } else {
        setState(() => _statusText = 'Waiting for offer...');
        if (_activeCallId != null) {
          await _callRepo.updateCallStatus(
            callId: _activeCallId!,
            status: 'active',
          );
        }
        // Retry `call-accepted` every 2s until the caller's SDP offer arrives.
        await _signaling.send('call-accepted', {'call_id': _activeCallId});
        _acceptRetryTimer?.cancel();
        _acceptRetryTimer = Timer.periodic(const Duration(seconds: 2), (_) {
          if (!mounted || _offerReceived) {
            _acceptRetryTimer?.cancel();
            return;
          }
          _signaling.send('call-accepted', {'call_id': _activeCallId});
        });
      }
    } catch (e, st) {
      debugPrint('Talku Call error: $e\n$st');
      if (mounted) {
        setState(() => _statusText = 'Unable to start call: $e');
      }
    }
  }

  void _markConnected() {
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    setState(() {
      _statusText = widget.isVideo ? 'Connected · Video' : 'Connected · HD Audio';
    });
    if (_timer == null || !_timer!.isActive) {
      _startTimer();
    }
    if (_activeCallId != null) {
      _callRepo.updateCallStatus(callId: _activeCallId!, status: 'active');
    }
  }

  Future<void> _sendOffer() async {
    if (_offerSent) return;
    _offerSent = true;
    _ringTimeoutTimer?.cancel();
    if (mounted) setState(() => _statusText = 'Sending offer...');
    final offer = await _webrtc.createOffer();
    await _signaling.send('offer', {'sdp': offer.sdp, 'sdpType': offer.type});
  }

  Future<void> _handleSignal(String event, Map<String, dynamic> payload) async {
    debugPrint('Talku Signal received: $event');
    try {
      switch (event) {
        case 'call-accepted':
          await _sendOffer();
        case 'offer':
          if (_offerReceived) return;
          _offerReceived = true;
          _acceptRetryTimer?.cancel();
          if (mounted) setState(() => _statusText = 'Sending answer...');
          final desc = RTCSessionDescription(
            payload['sdp'] as String?,
            (payload['sdpType'] as String?) ?? 'offer',
          );
          await _webrtc.setRemoteDescription(desc);
          final answer = await _webrtc.createAnswer();
          await _signaling.send('answer', {
            'sdp': answer.sdp,
            'sdpType': answer.type,
          });
        case 'answer':
          if (mounted) setState(() => _statusText = 'Connecting media...');
          final desc = RTCSessionDescription(
            payload['sdp'] as String?,
            (payload['sdpType'] as String?) ?? 'answer',
          );
          await _webrtc.setRemoteDescription(desc);
        case 'ice-candidate':
          final candidate = RTCIceCandidate(
            payload['candidate'] as String?,
            payload['sdpMid'] as String?,
            (payload['sdpMLineIndex'] as num?)?.toInt(),
          );
          await _webrtc.addIceCandidate(candidate);
        case 'hangup':
        case 'decline':
          if (mounted) Navigator.of(context).pop(_formattedDuration);
      }
    } catch (e, st) {
      debugPrint('Talku Signal ERROR ($event): $e\n$st');
      if (mounted) setState(() => _statusText = 'Signal error: $e');
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ringTimeoutTimer?.cancel();
    _acceptRetryTimer?.cancel();
    _callStatusChannel?.unsubscribe();
    _signaling.leave();
    _webrtc.dispose();
    super.dispose();
  }

  String get _formattedDuration {
    final mins = (_elapsedSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_elapsedSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Future<void> _endCall() async {
    if (_isLive) {
      await _signaling.send('hangup', {'call_id': _activeCallId});
      if (_activeCallId != null) {
        await _callRepo.updateCallStatus(
          callId: _activeCallId!,
          status: _elapsedSeconds > 0 ? 'ended' : 'missed',
        );
      }
      await PushCallkitService.endAllCalls();
    }
    if (mounted) Navigator.of(context).pop(_formattedDuration);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: TalkuColors.darkCanvas,
      body: SafeArea(
        child: Stack(
          children: [
            if (_isVideoEnabled)
              Positioned.fill(
                child: Container(
                  margin: const EdgeInsets.all(12),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xFF10221E), Color(0xFF081412)],
                    ),
                    border: Border.all(color: TalkuColors.darkBorder),
                  ),
                  child: (_isLive && _remoteHasVideo)
                      ? RTCVideoView(
                          _webrtc.remoteRenderer,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        )
                      : Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 44,
                                backgroundColor: TalkuColors.darkOutgoingBubble,
                                child: Text(
                                  widget.partnerName[0].toUpperCase(),
                                  style: const TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.w700,
                                    color: TalkuColors.darkPrimaryInk,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                '${widget.partnerName} · $_statusText',
                                style: const TextStyle(
                                  color: TalkuColors.darkMutedInk,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              )
            else
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: TalkuColors.signalMint.withValues(alpha: 0.35),
                          width: 4,
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 52,
                        backgroundColor: TalkuColors.darkOutgoingBubble,
                        child: Text(
                          widget.partnerName[0].toUpperCase(),
                          style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w700,
                            color: TalkuColors.darkPrimaryInk,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      widget.partnerName,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w600,
                        color: TalkuColors.darkPrimaryInk,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _statusText,
                      style: const TextStyle(
                        fontSize: 14,
                        color: TalkuColors.signalMint,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),

            // Top status bar
            Positioned(
              top: 16,
              left: 24,
              right: 24,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 14,
                        color: TalkuColors.signalMint,
                      ),
                      SizedBox(width: 6),
                      Text(
                        'End-to-End P2P',
                        style: TextStyle(
                          fontSize: 12,
                          color: TalkuColors.darkMutedInk,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: TalkuColors.darkSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: TalkuColors.darkBorder),
                    ),
                    child: Text(
                      _formattedDuration,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: TalkuColors.darkPrimaryInk,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Draggable Local PiP preview
            if (_isVideoEnabled)
              Positioned(
                right: _pipOffset.dx,
                top: _pipOffset.dy,
                child: GestureDetector(
                  onPanUpdate: (details) {
                    setState(() {
                      _pipOffset = Offset(
                        (_pipOffset.dx - details.delta.dx).clamp(12, 240),
                        (_pipOffset.dy + details.delta.dy).clamp(60, 480),
                      );
                    });
                  },
                  child: Container(
                    width: 104,
                    height: 148,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: TalkuColors.darkIncomingBubble,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: TalkuColors.signalMint,
                        width: 1.5,
                      ),
                    ),
                    child: Stack(
                      children: [
                        if (_isLive)
                          Positioned.fill(
                            child: RTCVideoView(
                              _webrtc.localRenderer,
                              mirror: _isFrontCamera,
                              objectFit: RTCVideoViewObjectFit
                                  .RTCVideoViewObjectFitCover,
                            ),
                          )
                        else
                          Center(
                            child: Text(
                              _isFrontCamera ? 'You (Front)' : 'You (Back)',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11,
                                color: TalkuColors.darkMutedInk,
                              ),
                            ),
                          ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: IconButton(
                            onPressed: () {
                              setState(() => _isFrontCamera = !_isFrontCamera);
                              if (_isLive) _webrtc.switchCamera();
                            },
                            icon: const Icon(
                              Icons.cameraswitch_outlined,
                              size: 18,
                              color: TalkuColors.darkPrimaryInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Bottom Control Dock
            Positioned(
              left: 20,
              right: 20,
              bottom: 24,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 12,
                ),
                decoration: BoxDecoration(
                  color: TalkuColors.darkSurface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: TalkuColors.darkBorder),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CallControlButton(
                      icon: _isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                      label: _isMuted ? 'Unmute' : 'Mute',
                      isActive: _isMuted,
                      onTap: () {
                        setState(() => _isMuted = !_isMuted);
                        if (_isLive) _webrtc.setMuted(_isMuted);
                      },
                    ),
                    _CallControlButton(
                      icon: _isSpeaker
                          ? Icons.volume_up_rounded
                          : Icons.hearing_rounded,
                      label: 'Speaker',
                      isActive: _isSpeaker,
                      onTap: () {
                        setState(() => _isSpeaker = !_isSpeaker);
                        if (_isLive) _webrtc.setSpeaker(_isSpeaker);
                      },
                    ),
                    _CallControlButton(
                      icon: _isVideoEnabled
                          ? Icons.videocam_rounded
                          : Icons.videocam_off_rounded,
                      label: 'Video',
                      isActive: _isVideoEnabled,
                      onTap: () {
                        setState(() => _isVideoEnabled = !_isVideoEnabled);
                        if (_isLive) _webrtc.setVideoEnabled(_isVideoEnabled);
                      },
                    ),
                    _CallControlButton(
                      icon: Icons.call_end_rounded,
                      label: 'End',
                      isDestructive: true,
                      onTap: _endCall,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CallControlButton extends StatelessWidget {
  const _CallControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
    this.isDestructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;
  final bool isDestructive;

  @override
  Widget build(BuildContext context) {
    final bg = isDestructive
        ? TalkuColors.coralRed
        : (isActive
            ? TalkuColors.darkOutgoingBubble
            : TalkuColors.darkIncomingBubble);
    final fg = isDestructive
        ? Colors.white
        : (isActive ? TalkuColors.signalMint : TalkuColors.darkPrimaryInk);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 52,
          height: 52,
          child: IconButton(
            onPressed: onTap,
            style: IconButton.styleFrom(backgroundColor: bg, foregroundColor: fg),
            icon: Icon(icon),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: TalkuColors.darkMutedInk,
          ),
        ),
      ],
    );
  }
}
