import 'dart:js_interop';

@JS('document')
external _JSDocument get _jsDocument;

@JS()
extension type _JSDocument._(JSObject _) implements JSObject {
  external bool? get pictureInPictureEnabled;
  external JSObject? get pictureInPictureElement;
  external JSPromise<JSAny?> exitPictureInPicture();
  external _JSNodeList querySelectorAll(String selector);
}

@JS()
extension type _JSNodeList._(JSObject _) implements JSObject {
  external int get length;
  external _JSVideoElement? item(int index);
}

@JS()
extension type _JSVideoElement._(JSObject _) implements JSObject {
  external int get readyState;
  external bool get muted;
  external int get videoWidth;
  external JSObject? get srcObject;
  external bool? get disablePictureInPicture;
  external JSPromise<JSAny?> requestPictureInPicture();
}

bool isWebPipSupported() {
  try {
    return _jsDocument.pictureInPictureEnabled == true;
  } catch (_) {
    return false;
  }
}

/// Toggles native browser Picture-in-Picture on the active remote WebRTC
/// `<video>` element so the call floats outside the browser tab/window.
Future<bool> toggleWebVideoPip() async {
  try {
    if (_jsDocument.pictureInPictureEnabled != true) return false;

    if (_jsDocument.pictureInPictureElement != null) {
      await _jsDocument.exitPictureInPicture().toDart;
      return false;
    }

    final nodes = _jsDocument.querySelectorAll('video');
    _JSVideoElement? preferredRemote;
    _JSVideoElement? fallbackVideo;

    for (var i = 0; i < nodes.length; i++) {
      final v = nodes.item(i);
      if (v == null) continue;
      if (v.disablePictureInPicture == true) continue;
      if (v.readyState < 1 && v.srcObject == null) continue;

      // Prefer a non-muted video track with actual video dimensions (remote stream).
      if (!v.muted && v.videoWidth > 0) {
        preferredRemote = v;
        break;
      }
      if (v.videoWidth > 0 && fallbackVideo == null) {
        fallbackVideo = v;
      } else {
        fallbackVideo ??= v;
      }
    }

    final target = preferredRemote ?? fallbackVideo;
    if (target == null) return false;

    await target.requestPictureInPicture().toDart;
    return true;
  } catch (_) {
    return false;
  }
}
