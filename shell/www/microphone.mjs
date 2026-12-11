const defaultInput = { id: "", name: "System default" };

export async function inputDevices() {
  const devices = await navigator.mediaDevices?.enumerateDevices().catch(() => []);
  return [defaultInput, ...(devices ?? [])
    .filter(device => device.kind === "audioinput" && device.deviceId && device.deviceId !== "default")
    .map((device, index) => ({ id: device.deviceId, name: device.label || `Microphone ${index + 1}` }))];
}

export async function startRecording(input, finished, signal) {
  if (!navigator.mediaDevices?.getUserMedia || typeof MediaRecorder === "undefined") {
    throw new Error("Microphone recording needs a supported browser on HTTPS or localhost.");
  }

  const stream = await navigator.mediaDevices.getUserMedia({
    audio: input.id ? { deviceId: { exact: input.id } } : true,
    video: false,
  });
  const release = () => {
    for (const track of stream.getTracks()) track.stop();
  };

  try {
    signal?.throwIfAborted();
    const recorder = new MediaRecorder(stream);
    const chunks = [];
    let fault;
    recorder.addEventListener("dataavailable", ({ data }) => {
      if (data.size) chunks.push(data);
    });
    recorder.addEventListener("error", event => {
      fault = event.error;
      release();
    });
    recorder.addEventListener("stop", () => {
      window.removeEventListener("pagehide", release);
      signal?.removeEventListener("abort", release);
      release();
      if (fault || !chunks.length) {
        finished({ error: fault?.message || "The microphone produced no audio." });
        return;
      }
      const type = recorder.mimeType || chunks[0].type;
      const extension = { "audio/mp4": "m4a", "audio/ogg": "ogg", "audio/webm": "webm" }[type.split(";")[0]] || "audio";
      finished({ file: new File(chunks, `recording.${extension}`, { type }) });
    }, { once: true });
    recorder.start();
    window.addEventListener("pagehide", release, { once: true });
    signal?.addEventListener("abort", release, { once: true });
    return {
      name: input.id ? input.name : stream.getAudioTracks()[0]?.label || input.name,
      stop() {
        if (recorder.state !== "inactive") recorder.stop();
      },
    };
  } catch (error) {
    release();
    throw error;
  }
}
