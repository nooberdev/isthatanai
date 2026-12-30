using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Collections.ObjectModel;

namespace IsThatAnAi
{
    /// <summary>
    /// Constantes públicas del algoritmo "is-that-an-ai native v1".
    /// </summary>
    public static class DetectorConstants
    {
        public const double MaxAgeDefault = 15000.0;
        public const double DefaultConfirmations = 3.0;
        public const double HumanMax = 0.22;
        public const double AiMin = 0.45;
        public const double EvidenceMin = 0.35;
        public const double HumanEvidenceMin = 0.50;
        public const double HumanSpanMs = 1500.0;
        public const double Decisive = 0.80;
        public const double Strong = 0.60;
        public const int CapPointer = 4096;
        public const int CapEvent = 2048;
        public const int CapPointerMax = 16384;
        public const int CapEventMax = 8192;
        public const int MousePointer = 0;
        public const int PrimaryButton = 0;
        public const double MaxHoldMs = 10000.0;

        public const string StateMeasuring = "measuring";
        public const string StateHuman = "human";
        public const string StateAi = "ai";

        internal static readonly string[] SignatureIdOrder = new string[]
        {
            "openai-skydive",
            "os-computer-use",
            "cdp-automation",
            "cloud-browser-agent",
            "llm-text-agent",
            "headless-input-agent",
            "challenge-evader",
            "replay-attack"
        };

        /// <summary>Orden canónico del catálogo de firmas (desempate estable).</summary>
        public static IList<string> SignatureIds
        {
            get { return new ReadOnlyCollection<string>(SignatureIdOrder); }
        }
    }

    /// <summary>Configuración opcional del detector. Los valores se acotan siempre.</summary>
    public sealed class Config
    {
        /// <summary>Ventana máxima de muestras en milisegundos (1000..120000).</summary>
        public double MaxAgeMs { get; set; }

        /// <summary>Evaluaciones consecutivas necesarias para cambiar de estado (1..10).</summary>
        public double Confirmations { get; set; }

        /// <summary>Permite que una firma con riesgo >= 0.80 decida de inmediato.</summary>
        public bool DecisiveSignatures { get; set; }

        /// <summary>MAX MODE (diagnóstico extremo). Requiere EthicsAck.</summary>
        public bool MaxMode { get; set; }

        /// <summary>Reconocimiento ético para MAX MODE (doble opt-in).</summary>
        public bool MaxModeEthicsAck { get; set; }

        public Config()
        {
            MaxAgeMs = DetectorConstants.MaxAgeDefault;
            Confirmations = DetectorConstants.DefaultConfirmations;
            DecisiveSignatures = false;
            MaxMode = false;
            MaxModeEthicsAck = false;
        }
    }

    /// <summary>Muestra de puntero. Solo contiene números.</summary>
    public struct PointerSample
    {
        public readonly double X;
        public readonly double Y;
        public readonly double T;
        public readonly int Kind;
        public readonly int PointerType;
        public readonly int Trusted;

        public PointerSample(double x, double y, double t, int kind, int pointerType, int trusted)
        {
            X = x;
            Y = y;
            T = t;
            Kind = kind;
            PointerType = pointerType;
            Trusted = trusted;
        }
    }

    /// <summary>Muestra de clic. Solo contiene números.</summary>
    public struct ClickSample
    {
        public readonly double X;
        public readonly double Y;
        public readonly double T;
        public readonly int Kind;
        public readonly int Button;
        public readonly int Trusted;

        public ClickSample(double x, double y, double t, int kind, int button, int trusted)
        {
            X = x;
            Y = y;
            T = t;
            Kind = kind;
            Button = button;
            Trusted = trusted;
        }
    }

    /// <summary>Muestra de teclado. Nunca guarda la tecla: solo la categoría.</summary>
    public struct KeySample
    {
        public readonly double T;
        public readonly int Kind;
        public readonly int Category;
        public readonly int Trusted;

        public KeySample(double t, int kind, int category, int trusted)
        {
            T = t;
            Kind = kind;
            Category = category;
            Trusted = trusted;
        }
    }

    /// <summary>Muestra de scroll. Solo deltas y origen.</summary>
    public struct ScrollSample
    {
        public readonly double Dx;
        public readonly double Dy;
        public readonly double T;
        public readonly int Trusted;
        public readonly int Source;

        public ScrollSample(double dx, double dy, double t, int trusted, int source)
        {
            Dx = dx;
            Dy = dy;
            T = t;
            Trusted = trusted;
            Source = source;
        }
    }

    /// <summary>Muestra de entrada de texto sin contenido: solo tipo y tiempo.</summary>
    public struct InputSample
    {
        public readonly double T;
        public readonly int InputType;
        public readonly int Trusted;

        public InputSample(double t, int inputType, int trusted)
        {
            T = t;
            InputType = inputType;
            Trusted = trusted;
        }
    }

/// <summary>Muestra de botón discreto (v1.1): mando, interruptor, pedal.</summary>
    public struct ButtonSample
    {
        public readonly double T;
        public readonly int Kind;
        public readonly int Button;
        public readonly int Trusted;

        public ButtonSample(double t, int kind, int button, int trusted)
        {
            T = t;
            Kind = kind;
            Button = button;
            Trusted = trusted;
        }
    }

    /// <summary>Muestra analógica (v1.1): stick, dial, mirada, sensor continuo.</summary>
    public struct AxisSample
    {
        public readonly double T;
        public readonly int Axis;
        public readonly double Value;
        public readonly int Trusted;

        public AxisSample(double t, int axis, double value, int trusted)
        {
            T = t;
            Axis = axis;
            Value = value;
            Trusted = trusted;
        }
    }

    /// <summary>Suceso categórico sin posición (v1.1): CLI, sesión, sensor.</summary>
    public struct DiscreteSample
    {
        public readonly double T;
        public readonly int Category;
        public readonly int Trusted;

        public DiscreteSample(double t, int category, int trusted)
        {
            T = t;
            Category = category;
            Trusted = trusted;
        }
    }
/// <summary>Estímulo de desafío (v1.2): categoría sin contenido.</summary>
    public struct ChallengeSample
    {
        public readonly double T;
        public readonly int Category;
        public readonly int Trusted;

        public ChallengeSample(double t, int category, int trusted)
        {
            T = t;
            Category = category;
            Trusted = trusted;
        }
    }

    /// <summary>MAX MODE: identidad exacta de tecla (id opaco, nunca el carácter).</summary>
    public struct ExactKeySample
    {
        public readonly double T;
        public readonly int Kind;
        public readonly int KeyId;
        public readonly int Trusted;

        public ExactKeySample(double t, int kind, int keyId, int trusted)
        {
            T = t;
            Kind = kind;
            KeyId = keyId;
            Trusted = trusted;
        }
    }

    /// <summary>MAX MODE: clic exacto con coordenadas completas.</summary>
    public struct ExactClickSample
    {
        public readonly double X;
        public readonly double Y;
        public readonly double T;
        public readonly int Kind;
        public readonly int Button;
        public readonly int Trusted;

        public ExactClickSample(double x, double y, double t, int kind, int button, int trusted)
        {
            X = x;
            Y = y;
            T = t;
            Kind = kind;
            Button = button;
            Trusted = trusted;
        }
    }

    internal struct FeedLogEntry
    {
        public readonly long Seq;
        public readonly int Buffer;
        public readonly double T;

        public FeedLogEntry(long seq, int buffer, double t)
        {
            Seq = seq;
            Buffer = buffer;
            T = t;
        }
    }
    /// <summary>Firma de agente detectada.</summary>
    public sealed class Signature
    {
        public string Id { get; private set; }
        public double Risk { get; private set; }
        public double Confidence { get; private set; }

        internal Signature(string id, double risk, double confidence)
        {
            Id = id;
            Risk = risk;
            Confidence = confidence;
        }
    }

    /// <summary>Resultado inmutable de una evaluación.</summary>
    public sealed class Verdict
    {
        public string State { get; private set; }
        public double Score { get; private set; }
        public double Confidence { get; private set; }
        public double SpanMs { get; private set; }
        public string Signature { get; private set; }
        public double SignatureRisk { get; private set; }
        public List<Signature> Signatures { get; private set; }
        public int Rejected { get; private set; }

        internal Verdict(
            string state,
            double score,
            double confidence,
            double spanMs,
            string signature,
            double signatureRisk,
            List<Signature> signatures,
            int rejected)
        {
            State = state;
            Score = score;
            Confidence = confidence;
            SpanMs = spanMs;
            Signature = signature;
            SignatureRisk = signatureRisk;
            Signatures = signatures;
            Rejected = rejected;
        }
    }

    internal struct WeightEntry
    {
        public readonly string Name;
        public readonly double Weight;

        public WeightEntry(string name, double weight)
        {
            Name = name;
            Weight = weight;
        }
    }

    internal static class MetricKeys
    {
        public const string Burst = "burst";
        public const string Cadence = "cadence";
        public const string ClickHold = "clickHold";
        public const string Warp = "warp";
        public const string NoApproach = "noApproach";
        public const string Hover = "hover";
        public const string Density = "density";
        public const string Untrusted = "untrusted";
        public const string ClickRhythm = "clickRhythm";
        public const string KeyRhythm = "keyRhythm";
        public const string ZeroHold = "zeroHold";
        public const string KeyHold = "keyHold";
        public const string Paste = "paste";
        public const string OrphanText = "orphanText";
        public const string TextRhythm = "textRhythm";
        public const string ExactRhythm = "exactRhythm";
        public const string ScrollUniformity = "scrollUniformity";
        public const string ButtonRhythm = "buttonRhythm";
        public const string ButtonHold = "buttonHold";
        public const string ZeroButtonHold = "zeroButtonHold";
        public const string DiscreteRhythm = "discreteRhythm";
        public const string DiscreteBurst = "discreteBurst";
        public const string AxisUniformity = "axisUniformity";
        public const string ChallengeRisk = "challengeRisk";
    }

    internal static class VolumeKeys
    {
        public const string Moves = "moves";
        public const string Downs = "downs";
        public const string KeyDowns = "keyDowns";
        public const string Inputs = "inputs";
        public const string WheelScrolls = "wheelScrolls";
        public const string Clicks = "clicks";
        public const string Keys = "keys";
        public const string GlobalEvents = "globalEvents";
        public const string ClickIntervals = "clickIntervals";
        public const string Navigation = "navigation";
        public const string TrustedShare = "trustedShare";
        public const string ButtonDowns = "buttonDowns";
        public const string DiscreteEvents = "discreteEvents";
        public const string AxisSamples = "axisSamples";
        public const string Challenges = "challenges";
        public const string Answered = "answered";
    }

    internal sealed class MetricData
    {
        public readonly Dictionary<string, double> Metrics;
        public readonly Dictionary<string, double> Volume;

        public MetricData(Dictionary<string, double> metrics, Dictionary<string, double> volume)
        {
            Metrics = metrics;
            Volume = volume;
        }
    }

    /// <summary>
    /// Detector nativo: solo números, memoria acotada y veredicto fail-closed.
    /// No usa red, disco, aleatoriedad ni el reloj del sistema.
    /// </summary>
    public sealed class Detector
    {
        private enum BufferKind
        {
            Points = 0,
            Clicks = 1,
            Keys = 2,
            Scrolls = 3,
            Inputs = 4,
            Buttons = 5,
            Axes = 6,
            Discretes = 7,
            Challenges = 8
        }

        private readonly int _maxAgeMs;
        private readonly int _confirmations;
        private readonly bool _decisiveSignatures;

        private readonly List<PointerSample> _points = new List<PointerSample>();
        private readonly List<ClickSample> _clicks = new List<ClickSample>();
        private readonly List<KeySample> _keys = new List<KeySample>();
        private readonly List<ScrollSample> _scrolls = new List<ScrollSample>();
        private readonly List<InputSample> _inputs = new List<InputSample>();
        private readonly List<ButtonSample> _buttons = new List<ButtonSample>();
        private readonly List<AxisSample> _axes = new List<AxisSample>();
        private readonly List<DiscreteSample> _discretes = new List<DiscreteSample>();
        private readonly List<ChallengeSample> _challenges = new List<ChallengeSample>();
        private readonly List<ExactKeySample> _exactKeys = new List<ExactKeySample>();
        private readonly List<ExactClickSample> _exactClicks = new List<ExactClickSample>();
        private readonly List<FeedLogEntry> _feedLog = new List<FeedLogEntry>();
        private readonly List<string> _audit = new List<string>();
        private readonly HashSet<ulong> _fingerprints = new HashSet<ulong>();
        private readonly Queue<ulong> _fpOrder = new Queue<ulong>();
        private readonly bool[] _seenBuffers = new bool[9];
        private ulong _streamHash = 14695981039346656037UL;
        private ulong _windowHash = 14695981039346656037UL;
        private int _windowCount;
        private List<long> _windowFirst;
        private bool _windowVaried;
        private bool _replaySuspected;
        private long _pendingDtMs;
        private long _seq;
        private int _sensitiveOmitted;
        private bool _maxMode;

        // Cada buffer valida su propia monotonía: los hooks del SO intercalan categorías.
        private readonly double[] _last = new double[9];
        private double _lastTime;

        private int _accepted;
        private int _rejected;
        private int _rollbacks;
        private bool _integrityFailed;

        private int _aiCounter;
        private int _humanCounter;
        private string _state = DetectorConstants.StateMeasuring;

        public Detector() : this(null)
        {
        }

        public Detector(Config config)
        {
            double age = config != null ? config.MaxAgeMs : DetectorConstants.MaxAgeDefault;
            double confirmations = config != null ? config.Confirmations : DetectorConstants.DefaultConfirmations;

            _maxAgeMs = IsFinite(age)
                ? (int)Clamp(age, 1000.0, 120000.0)
                : (int)DetectorConstants.MaxAgeDefault;
            _confirmations = IsFinite(confirmations)
                ? (int)Clamp(confirmations, 1.0, 10.0)
                : (int)DetectorConstants.DefaultConfirmations;
            _decisiveSignatures = config != null && config.DecisiveSignatures;
            bool wantsMax = config != null && config.MaxMode;
            bool ack = config != null && config.MaxModeEthicsAck;
            _maxMode = wantsMax && ack;
            if (_maxMode)
            {
                AuditEvent("max_mode_enabled");
            }
            else if (wantsMax)
            {
                AuditEvent("max_mode_denied");
            }
        }

        public bool MaxMode
        {
            get { return _maxMode; }
        }

        public bool ReplaySuspected
        {
            get { return _replaySuspected; }
        }

        /// <summary>MAX MODE exige reconocimiento explícito (ética mínima).</summary>
        public bool SetMaxMode(bool enabled, bool ack)
        {
            if (enabled && !ack)
            {
                AuditEvent("max_mode_denied");
                return false;
            }
            _maxMode = enabled;
            AuditEvent(_maxMode ? "max_mode_enabled" : "max_mode_disabled");
            return true;
        }

        /// <summary>Vacía trazas exactas y registro de orden (auditoría queda).</summary>
        public void ClearMaxTrace()
        {
            _exactKeys.Clear();
            _exactClicks.Clear();
            _feedLog.Clear();
            AuditEvent("trace_cleared");
        }

        private void AuditEvent(string name)
        {
            _audit.Add(name);
            if (_audit.Count > 1024)
            {
                _audit.RemoveRange(0, _audit.Count - 1024);
            }
        }

        private int CapFor(BufferKind buffer)
        {
            bool points = buffer == BufferKind.Points;
            if (_maxMode)
            {
                return points ? DetectorConstants.CapPointerMax : DetectorConstants.CapEventMax;
            }
            return points ? DetectorConstants.CapPointer : DetectorConstants.CapEvent;
        }

        public int MaxAgeMs
        {
            get { return _maxAgeMs; }
        }

        public int Confirmations
        {
            get { return _confirmations; }
        }

        public bool DecisiveSignatures
        {
            get { return _decisiveSignatures; }
        }

        public int AcceptedCount
        {
            get { return _accepted; }
        }

        public int RejectedCount
        {
            get { return _rejected; }
        }

        public int RollbackCount
        {
            get { return _rollbacks; }
        }

        public bool IntegrityFailed
        {
            get { return _integrityFailed; }
        }

        // ------------------------------------------------------------------ ingesta

        public void FeedPointer(double x, double y, double t, int kind, int pointerType, int trusted)
        {
            if (!IsFinite(x) || !IsFinite(y) || !IsFinite(t) || t < 0.0)
            {
                Reject();
                return;
            }
            if ((kind != 0 && kind != 1 && kind != 2) || pointerType < 0 || pointerType > 3)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Points, t))
            {
                return;
            }
            Commit(BufferKind.Points, t);
            _points.Add(new PointerSample(x, y, t, kind, pointerType, NormalizeTrusted(trusted)));
            Trim(_points, CapFor(BufferKind.Points));
            AfterAccept(BufferKind.Points, Quantized(_points[_points.Count - 1]), t);
        }

        public void FeedClick(double x, double y, double t, int kind, int button, int trusted)
        {
            if (!IsFinite(x) || !IsFinite(y) || !IsFinite(t) || t < 0.0)
            {
                Reject();
                return;
            }
            if (kind != 0 && kind != 1)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Clicks, t))
            {
                return;
            }
            Commit(BufferKind.Clicks, t);
            _clicks.Add(new ClickSample(x, y, t, kind, button, NormalizeTrusted(trusted)));
            Trim(_clicks, CapFor(BufferKind.Clicks));
            AfterAccept(BufferKind.Clicks, Quantized(_clicks[_clicks.Count - 1]), t);
        }

        public void FeedKey(double t, int kind, int category, int trusted)
        {
            if (!IsFinite(t) || t < 0.0 || (kind != 0 && kind != 1) || category < 0 || category > 7)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Keys, t))
            {
                return;
            }
            Commit(BufferKind.Keys, t);
            _keys.Add(new KeySample(t, kind, category, NormalizeTrusted(trusted)));
            Trim(_keys, CapFor(BufferKind.Keys));
            AfterAccept(BufferKind.Keys, Quantized(_keys[_keys.Count - 1]), t);
        }

        public void FeedScroll(double dx, double dy, double t, int trusted, int source)
        {
            if (!IsFinite(dx) || !IsFinite(dy) || !IsFinite(t) || t < 0.0 || (source != 0 && source != 1))
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Scrolls, t))
            {
                return;
            }
            Commit(BufferKind.Scrolls, t);
            _scrolls.Add(new ScrollSample(dx, dy, t, NormalizeTrusted(trusted), source));
            Trim(_scrolls, CapFor(BufferKind.Scrolls));
            AfterAccept(BufferKind.Scrolls, Quantized(_scrolls[_scrolls.Count - 1]), t);
        }

        public void FeedInput(double t, int inputType, int trusted)
        {
            if (!IsFinite(t) || t < 0.0 || inputType < 0 || inputType > 5)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Inputs, t))
            {
                return;
            }
            Commit(BufferKind.Inputs, t);
            _inputs.Add(new InputSample(t, inputType, NormalizeTrusted(trusted)));
            Trim(_inputs, CapFor(BufferKind.Inputs));
            AfterAccept(BufferKind.Inputs, Quantized(_inputs[_inputs.Count - 1]), t);
        }
        /// <summary>v1.1: pulsación discreta sin ratón (mando, interruptor, pedal).</summary>
        public void FeedButton(double t, int kind, int button, int trusted)
        {
            if (!IsFinite(t) || t < 0.0 || (kind != 0 && kind != 1) || button < 0 || button > 255)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Buttons, t))
            {
                return;
            }
            Commit(BufferKind.Buttons, t);
            _buttons.Add(new ButtonSample(t, kind, button, NormalizeTrusted(trusted)));
            Trim(_buttons, CapFor(BufferKind.Buttons));
            AfterAccept(BufferKind.Buttons, Quantized(_buttons[_buttons.Count - 1]), t);
        }

        /// <summary>v1.1: muestra analógica (stick, dial, mirada, sensor continuo).</summary>
        public void FeedAxis(double t, int axis, double value, int trusted)
        {
            if (!IsFinite(t) || !IsFinite(value) || t < 0.0 || axis < 0 || axis > 3)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Axes, t))
            {
                return;
            }
            Commit(BufferKind.Axes, t);
            _axes.Add(new AxisSample(t, axis, value, NormalizeTrusted(trusted)));
            Trim(_axes, CapFor(BufferKind.Axes));
            AfterAccept(BufferKind.Axes, Quantized(_axes[_axes.Count - 1]), t);
        }

        /// <summary>v1.1: suceso categórico sin posición (CLI, sesión, sensor).</summary>
        public void FeedDiscrete(double t, int category, int trusted)
        {
            if (!IsFinite(t) || t < 0.0 || category < 0 || category > 15)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Discretes, t))
            {
                return;
            }
            Commit(BufferKind.Discretes, t);
            _discretes.Add(new DiscreteSample(t, category, NormalizeTrusted(trusted)));
            Trim(_discretes, CapFor(BufferKind.Discretes));
            AfterAccept(BufferKind.Discretes, Quantized(_discretes[_discretes.Count - 1]), t);
        }

/// <summary>v1.2: estímulo de desafío impredecible (categoría, sin contenido).</summary>
        public void FeedChallenge(double t, int category, int trusted)
        {
            if (!IsFinite(t) || t < 0.0 || category < 0 || category > 15)
            {
                Reject();
                return;
            }
            if (!CanAccept(BufferKind.Challenges, t))
            {
                return;
            }
            Commit(BufferKind.Challenges, t);
            _challenges.Add(new ChallengeSample(t, category, NormalizeTrusted(trusted)));
            Trim(_challenges, CapFor(BufferKind.Challenges));
            AfterAccept(BufferKind.Challenges, Quantized(_challenges[_challenges.Count - 1]), t);
        }

        /// <summary>
        /// MAX MODE: identidad exacta de tecla (id opaco 0..1023, nunca el carácter).
        /// Alimenta el buffer numérico normal; si sensitive=true, la identidad
        /// exacta se descarta siempre (ética mínima).
        /// </summary>
        public void FeedKeyExact(double t, int kind, int keyId, int category, int trusted, bool sensitive)
        {
            if (!IsFinite(t) || t < 0.0 || (kind != 0 && kind != 1)
                || keyId < 0 || keyId > 1023 || category < 0 || category > 7)
            {
                Reject();
                return;
            }
            int before = _accepted;
            if (!CanAccept(BufferKind.Keys, t))
            {
                return;
            }
            Commit(BufferKind.Keys, t);
            KeySample sample = new KeySample(t, kind, category, NormalizeTrusted(trusted));
            _keys.Add(sample);
            Trim(_keys, CapFor(BufferKind.Keys));
            AfterAccept(BufferKind.Keys, Quantized(sample), t);
            if (_accepted == before) return;
            if (sensitive)
            {
                _sensitiveOmitted++;
            }
            else if (_maxMode)
            {
                _exactKeys.Add(new ExactKeySample(t, kind, keyId, NormalizeTrusted(trusted)));
                if (_exactKeys.Count > 8192) _exactKeys.RemoveRange(0, _exactKeys.Count - 8192);
            }
        }

        /// <summary>
        /// MAX MODE: clic exacto (coordenadas completas) salvo muestra sensible.
        /// </summary>
        public void FeedClickExact(double x, double y, double t, int kind, int button, int trusted, bool sensitive)
        {
            if (!IsFinite(x) || !IsFinite(y) || !IsFinite(t) || t < 0.0 || (kind != 0 && kind != 1))
            {
                Reject();
                return;
            }
            int before = _accepted;
            if (!CanAccept(BufferKind.Clicks, t))
            {
                return;
            }
            Commit(BufferKind.Clicks, t);
            ClickSample sample = new ClickSample(x, y, t, kind, button, NormalizeTrusted(trusted));
            _clicks.Add(sample);
            Trim(_clicks, CapFor(BufferKind.Clicks));
            AfterAccept(BufferKind.Clicks, Quantized(sample), t);
            if (_accepted == before) return;
            if (sensitive)
            {
                _sensitiveOmitted++;
            }
            else if (_maxMode)
            {
                _exactClicks.Add(new ExactClickSample(x, y, t, kind, button, NormalizeTrusted(trusted)));
                if (_exactClicks.Count > 8192) _exactClicks.RemoveRange(0, _exactClicks.Count - 8192);
            }
        }
        private void Reject()
        {
            _rejected++;
        }

        private bool CanAccept(BufferKind buffer, double time)
        {
            if (time < _last[(int)buffer] - 5.0)
            {
                _rollbacks++;
                Reject();
                if (_rollbacks >= 3)
                {
                    _integrityFailed = true;
                }
                return false;
            }
            _pendingDtMs = _seenBuffers[(int)buffer]
                ? (long)Math.Floor(time - _last[(int)buffer] + 0.5)
                : 0L;
            return true;
        }

        private void Commit(BufferKind buffer, double time)
        {
            if (time > _last[(int)buffer])
            {
                _last[(int)buffer] = time;
            }
            if (time > _lastTime)
            {
                _lastTime = time;
            }
            _accepted++;
        }

private static long Round100(double value)
        {
            return (long)Math.Floor(value * 100.0 + 0.5);
        }

        private static long Round1000(double value)
        {
            return (long)Math.Floor(value * 1000.0 + 0.5);
        }

        private static ulong FnvUpdate(ulong hash, List<long> ints)
        {
            unchecked
            {
                foreach (long number in ints)
                {
                    ulong bits = (ulong)number;
                    for (int index = 0; index < 8; index++)
                    {
                        hash ^= (byte)(bits >> (8 * index));
                        hash *= 1099511628211UL;
                    }
                }
            }
            return hash;
        }

        private static bool ListsEqual(List<long> left, List<long> right)
        {
            if (left.Count != right.Count) return false;
            for (int index = 0; index < left.Count; index++)
            {
                if (left[index] != right[index]) return false;
            }
            return true;
        }

        private static List<long> Quantized(PointerSample s)
        {
            return new List<long> { 0, Round100(s.X), Round100(s.Y), s.Kind, s.PointerType };
        }

        private static List<long> Quantized(ClickSample s)
        {
            return new List<long> { 1, Round100(s.X), Round100(s.Y), s.Kind, s.Button };
        }

        private static List<long> Quantized(KeySample s)
        {
            return new List<long> { 2, s.Kind, s.Category };
        }

        private static List<long> Quantized(ScrollSample s)
        {
            return new List<long> { 3, Round100(s.Dx), Round100(s.Dy), s.Source };
        }

        private static List<long> Quantized(InputSample s)
        {
            return new List<long> { 4, s.InputType };
        }

        private static List<long> Quantized(ButtonSample s)
        {
            return new List<long> { 5, s.Kind, s.Button };
        }

        private static List<long> Quantized(AxisSample s)
        {
            return new List<long> { 6, s.Axis, Round1000(s.Value) };
        }

        private static List<long> Quantized(DiscreteSample s)
        {
            return new List<long> { 7, s.Category };
        }

        private static List<long> Quantized(ChallengeSample s)
        {
            return new List<long> { 8, s.Category };
        }

        // Integridad v1.2: hash de cadena + huellas de replay + log MAX MODE.
        private void AfterAccept(BufferKind buffer, List<long> baseInts, double t)
        {
            List<long> streamTuple = new List<long>(baseInts);
            streamTuple.Add((long)Math.Floor(t + 0.5));
            _streamHash = FnvUpdate(_streamHash, streamTuple);

            List<long> windowTuple = new List<long>(baseInts);
            windowTuple.Add(_pendingDtMs);
            _windowHash = FnvUpdate(_windowHash, windowTuple);
            if (_windowFirst == null)
            {
                _windowFirst = windowTuple;
            }
            else if (!ListsEqual(windowTuple, _windowFirst))
            {
                _windowVaried = true;
            }
            _windowCount++;
            if (_windowCount == 32)
            {
                if (_windowVaried)
                {
                    if (_fingerprints.Contains(_windowHash))
                    {
                        _replaySuspected = true;
                    }
                    else
                    {
                        _fingerprints.Add(_windowHash);
                        _fpOrder.Enqueue(_windowHash);
                        while (_fpOrder.Count > 1024)
                        {
                            ulong old = _fpOrder.Dequeue();
                            _fingerprints.Remove(old);
                        }
                    }
                }
                _windowHash = 14695981039346656037UL;
                _windowCount = 0;
                _windowFirst = null;
                _windowVaried = false;
            }
            _seenBuffers[(int)buffer] = true;
            if (_maxMode)
            {
                _feedLog.Add(new FeedLogEntry(_seq++, (int)buffer, t));
                if (_feedLog.Count > 8192)
                {
                    _feedLog.RemoveRange(0, _feedLog.Count - 8192);
                }
            }
        }

        /// <summary>Hash de cadena FNV-1a del stream aceptado (v1.2).</summary>
        public ulong StreamHash()
        {
            return _streamHash;
        }
        private static string JsonDouble(double value)
        {
            return value.ToString("R", CultureInfo.InvariantCulture);
        }

        private static string JsonBool(bool value)
        {
            return value ? "true" : "false";
        }

        /// <summary>
        /// MAX MODE: informe de diagnóstico JSON (solo números e ids opacos).
        /// Cada llamada queda auditada. Sin MAX MODE, exactKeys/exactClicks
        /// van vacíos y no hay registro de orden.
        /// </summary>
        public string DebugReport()
        {
            AuditEvent("report_exported");
            MetricData data = ComputeMetrics();
            Dictionary<string, double> metrics = data.Metrics;
            Dictionary<string, double> volume = data.Volume;

            List<string> metricKeys = new List<string>(metrics.Keys);
            metricKeys.Sort(StringComparer.Ordinal);

            // Señales presentes (mismos pesos que Evaluate).
            StringBuilder signalsJson = new StringBuilder();
            WeightEntry[][] signalSets = new WeightEntry[][]
            {
                MouseSignal, ClickSignal, KeyboardSignal, ScrollSignal,
                GuardrailSignal, DiscreteSignal, AnalogSignal, ChallengeSignal
            };
            string[] signalNames = new string[]
            {
                "mouse", "click", "keyboard", "scroll",
                "guardrail", "discrete", "analog", "challenge"
            };
            for (int index = 0; index < signalSets.Length; index++)
            {
                double signalValue;
                if (TryWeighted(metrics, signalSets[index], out signalValue))
                {
                    if (signalsJson.Length > 0) signalsJson.Append(",");
                    signalsJson.Append("\"").Append(signalNames[index]).Append("\":");
                    signalsJson.Append(JsonDouble(signalValue));
                }
            }

            // Racha máxima del mismo buffer en orden de alimentación.
            int maxRun = 0;
            int run = 0;
            int previousBuffer = -1;
            for (int index = 0; index < _feedLog.Count; index++)
            {
                if (_feedLog[index].Buffer == previousBuffer) { run++; }
                else { previousBuffer = _feedLog[index].Buffer; run = 1; }
                if (run > maxRun) maxRun = run;
            }

            // Cuantización de tiempos retenidos (diagnóstico MAX MODE).
            long quantized = 0;
            long totalTimes = 0;
            for (int index = 0; index < _points.Count; index++) { totalTimes++; if ((long)Math.Floor(_points[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _clicks.Count; index++) { totalTimes++; if ((long)Math.Floor(_clicks[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _keys.Count; index++) { totalTimes++; if ((long)Math.Floor(_keys[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _scrolls.Count; index++) { totalTimes++; if ((long)Math.Floor(_scrolls[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _inputs.Count; index++) { totalTimes++; if ((long)Math.Floor(_inputs[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _buttons.Count; index++) { totalTimes++; if ((long)Math.Floor(_buttons[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _axes.Count; index++) { totalTimes++; if ((long)Math.Floor(_axes[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _discretes.Count; index++) { totalTimes++; if ((long)Math.Floor(_discretes[index].T + 0.5) % 4 == 0) quantized++; }
            for (int index = 0; index < _challenges.Count; index++) { totalTimes++; if ((long)Math.Floor(_challenges[index].T + 0.5) % 4 == 0) quantized++; }
            double quantizedShare = totalTimes > 0 ? (double)quantized / totalTimes : 0.0;

            // Emparejamiento desafío-respuesta para el informe.
            List<double> reportResponses = new List<double>();
            for (int index = 0; index < _buttons.Count; index++) { if (_buttons[index].Kind == 0) reportResponses.Add(_buttons[index].T); }
            for (int index = 0; index < _clicks.Count; index++) { if (_clicks[index].Kind == 0 && _clicks[index].Button == DetectorConstants.PrimaryButton) reportResponses.Add(_clicks[index].T); }
            for (int index = 0; index < _keys.Count; index++) { if (_keys[index].Kind == 0) reportResponses.Add(_keys[index].T); }
            reportResponses.Sort();
            List<ChallengeSample> sortedChallenges = StableSort(_challenges, delegate(ChallengeSample item) { return item.T; });
            StringBuilder challengesJson = new StringBuilder();
            {
                int responseIndex = 0;
                for (int index = 0; index < sortedChallenges.Count; index++)
                {
                    double start = sortedChallenges[index].T;
                    while (responseIndex < reportResponses.Count && reportResponses[responseIndex] < start) responseIndex++;
                    string rtText = "null";
                    if (responseIndex < reportResponses.Count && reportResponses[responseIndex] <= start + 2000.0)
                    {
                        rtText = JsonDouble(reportResponses[responseIndex] - start);
                        responseIndex++;
                    }
                    if (challengesJson.Length > 0) challengesJson.Append(",");
                    challengesJson.Append("{\"t\":").Append(JsonDouble(start)).Append(",\"rt\":").Append(rtText).Append("}");
                }
            }

            StringBuilder auditJson = new StringBuilder();
            for (int index = 0; index < _audit.Count; index++)
            {
                if (auditJson.Length > 0) auditJson.Append(",");
                auditJson.Append("\"").Append(_audit[index]).Append("\"");
            }

            StringBuilder exactKeysJson = new StringBuilder();
            StringBuilder exactClicksJson = new StringBuilder();
            if (_maxMode)
            {
                for (int index = 0; index < _exactKeys.Count; index++)
                {
                    if (exactKeysJson.Length > 0) exactKeysJson.Append(",");
                    ExactKeySample item = _exactKeys[index];
                    exactKeysJson.Append("{\"t\":").Append(JsonDouble(item.T))
                        .Append(",\"kind\":").Append(item.Kind.ToString(CultureInfo.InvariantCulture))
                        .Append(",\"key\":").Append(item.KeyId.ToString(CultureInfo.InvariantCulture)).Append("}");
                }
                for (int index = 0; index < _exactClicks.Count; index++)
                {
                    if (exactClicksJson.Length > 0) exactClicksJson.Append(",");
                    ExactClickSample item = _exactClicks[index];
                    exactClicksJson.Append("{\"x\":").Append(JsonDouble(item.X))
                        .Append(",\"y\":").Append(JsonDouble(item.Y))
                        .Append(",\"t\":").Append(JsonDouble(item.T))
                        .Append(",\"kind\":").Append(item.Kind.ToString(CultureInfo.InvariantCulture))
                        .Append(",\"button\":").Append(item.Button.ToString(CultureInfo.InvariantCulture)).Append("}");
                }
            }

            StringBuilder metricsJson = new StringBuilder();
            for (int index = 0; index < metricKeys.Count; index++)
            {
                if (metricsJson.Length > 0) metricsJson.Append(",");
                metricsJson.Append("\"").Append(metricKeys[index]).Append("\":");
                metricsJson.Append(JsonDouble(metrics[metricKeys[index]]));
            }

            StringBuilder result = new StringBuilder();
            result.Append("{");
            result.Append("\"maxMode\":").Append(JsonBool(_maxMode));
            result.Append(",\"ethicsAck\":").Append(JsonBool(_maxMode));
            result.Append(",\"streamHash\":").Append(_streamHash.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"replaySuspected\":").Append(JsonBool(_replaySuspected));
            result.Append(",\"fingerprints\":").Append(_fingerprints.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"feedLog\":").Append(_feedLog.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"maxFeedRun\":").Append(maxRun.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"quantizedShare4ms\":").Append(JsonDouble(quantizedShare));
            result.Append(",\"sensitiveOmitted\":").Append(_sensitiveOmitted.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"buffers\":{\"points\":").Append(_points.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"clicks\":").Append(_clicks.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"keys\":").Append(_keys.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"scrolls\":").Append(_scrolls.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"inputs\":").Append(_inputs.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"buttons\":").Append(_buttons.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"axes\":").Append(_axes.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"discretes\":").Append(_discretes.Count.ToString(CultureInfo.InvariantCulture));
            result.Append(",\"challenges\":").Append(_challenges.Count.ToString(CultureInfo.InvariantCulture));
            result.Append("}");
            result.Append(",\"metrics\":{").Append(metricsJson.ToString()).Append("}");
            result.Append(",\"signals\":{").Append(signalsJson.ToString()).Append("}");
            result.Append(",\"challenges\":[").Append(challengesJson.ToString()).Append("]");
            result.Append(",\"audit\":[").Append(auditJson.ToString()).Append("]");
            result.Append(",\"exactKeys\":[").Append(exactKeysJson.ToString()).Append("]");
            result.Append(",\"exactClicks\":[").Append(exactClicksJson.ToString()).Append("]");
            result.Append("}");
            return result.ToString();
        }
        private static void Trim<T>(List<T> items, int capacity)
        {
            if (items.Count > capacity)
            {
                items.RemoveRange(0, items.Count - capacity);
            }
        }

        private static int NormalizeTrusted(int trusted)
        {
            return trusted == 0 ? 0 : 1;
        }

        // ------------------------------------------------------------------ ayudas

        private static bool IsFinite(double value)
        {
            return !double.IsNaN(value) && !double.IsInfinity(value);
        }

        private static double Clamp(double value, double low, double high)
        {
            if (double.IsNaN(value))
            {
                return low;
            }
            if (value < low)
            {
                return low;
            }
            if (value > high)
            {
                return high;
            }
            return value;
        }

        private static double Linear(double value, double low, double high)
        {
            if (high <= low)
            {
                return 0.0;
            }
            return Clamp((value - low) / (high - low), 0.0, 1.0);
        }

        private static double Mean(List<double> values)
        {
            if (values.Count == 0)
            {
                return 0.0;
            }
            double total = 0.0;
            for (int index = 0; index < values.Count; index++)
            {
                total += values[index];
            }
            return total / values.Count;
        }

        private static double Median(List<double> values)
        {
            if (values.Count == 0)
            {
                return 0.0;
            }
            List<double> ordered = new List<double>(values);
            ordered.Sort();
            int middle = ordered.Count / 2;
            if (ordered.Count % 2 == 1)
            {
                return ordered[middle];
            }
            return (ordered[middle - 1] + ordered[middle]) / 2.0;
        }

        private static double StdDev(List<double> values)
        {
            if (values.Count == 0)
            {
                return 0.0;
            }
            double mu = Mean(values);
            double total = 0.0;
            for (int index = 0; index < values.Count; index++)
            {
                double delta = values[index] - mu;
                total += delta * delta;
            }
            return Math.Sqrt(total / values.Count);
        }

        private static double Cv(List<double> values)
        {
            double mu = Mean(values);
            if (mu <= 0.0)
            {
                return 0.0;
            }
            return StdDev(values) / mu;
        }

        private static double Distance(double dx, double dy)
        {
            return Math.Sqrt(dx * dx + dy * dy);
        }

        /// <summary>Intervalos positivos entre tiempos ordenados.</summary>
        private static List<double> Intervals(List<double> times)
        {
            List<double> ordered = new List<double>(times);
            ordered.Sort();
            List<double> result = new List<double>();
            for (int index = 1; index < ordered.Count; index++)
            {
                double gap = ordered[index] - ordered[index - 1];
                if (gap > 0.0)
                {
                    result.Add(gap);
                }
            }
            return result;
        }

        /// <summary>Ordena de forma estable por tiempo: empate conserva el orden de ingesta.</summary>
        private static List<T> StableSort<T>(List<T> source, Func<T, double> key)
        {
            int count = source.Count;
            double[] keys = new double[count];
            int[] order = new int[count];
            for (int index = 0; index < count; index++)
            {
                keys[index] = key(source[index]);
                order[index] = index;
            }
            Array.Sort(order, delegate(int left, int right)
            {
                int byKey = keys[left].CompareTo(keys[right]);
                if (byKey != 0)
                {
                    return byKey;
                }
                return left.CompareTo(right);
            });
            List<T> result = new List<T>(count);
            for (int index = 0; index < count; index++)
            {
                result.Add(source[order[index]]);
            }
            return result;
        }

        private static bool TryFormulaRhythm(List<double> values, out double result)
        {
            result = 0.0;
            if (values.Count < 8)
            {
                return false;
            }
            double mu = Mean(values);
            double deviation = StdDev(values);
            double variation = mu > 0.0 ? deviation / mu : 1.0;
            double center = Median(values);
            int exactCount = 0;
            for (int index = 0; index < values.Count; index++)
            {
                if (Math.Abs(values[index] - center) <= 0.5)
                {
                    exactCount++;
                }
            }
            double exact = (double)exactCount / values.Count;
            // Guarda de calibración: ritmo lento regular (escaneo ~1 s) no puntúa por CV.
            double spreadRisk = mu > 600.0 ? 0.0 : 1.0 - Linear(variation, 0.02, 0.25);
            double exactRisk = Linear(exact, 0.5, 0.9);
            result = Math.Max(spreadRisk, exactRisk);
            return true;
        }

        private static bool TryWeighted(
            Dictionary<string, double> metrics,
            WeightEntry[] weights,
            out double result)
        {
            double total = 0.0;
            double accumulated = 0.0;
            for (int index = 0; index < weights.Length; index++)
            {
                double value;
                if (!metrics.TryGetValue(weights[index].Name, out value))
                {
                    continue;
                }
                total += weights[index].Weight;
                accumulated += weights[index].Weight * value;
            }
            if (total <= 0.0)
            {
                result = 0.0;
                return false;
            }
            result = Clamp(accumulated / total, 0.0, 1.0);
            return true;
        }

        private MetricData ComputeMetrics()
        {
            List<PointerSample> moves = new List<PointerSample>();
            for (int index = 0; index < _points.Count; index++)
            {
                PointerSample point = _points[index];
                if (point.Kind == 0 && point.PointerType != 3)
                {
                    moves.Add(point);
                }
            }
            moves = StableSort(moves, delegate(PointerSample item) { return item.T; });

            List<ClickSample> clicks = StableSort(_clicks, delegate(ClickSample item) { return item.T; });
            List<KeySample> keys = StableSort(_keys, delegate(KeySample item) { return item.T; });
            List<ScrollSample> scrolls = StableSort(_scrolls, delegate(ScrollSample item) { return item.T; });
            List<InputSample> inputs = StableSort(_inputs, delegate(InputSample item) { return item.T; });
            List<ButtonSample> buttons = StableSort(_buttons, delegate(ButtonSample item) { return item.T; });
            List<AxisSample> axes = StableSort(_axes, delegate(AxisSample item) { return item.T; });
            List<DiscreteSample> discretes = StableSort(_discretes, delegate(DiscreteSample item) { return item.T; });
            List<ChallengeSample> challenges = StableSort(_challenges, delegate(ChallengeSample item) { return item.T; });

            List<ClickSample> downs = new List<ClickSample>();
            for (int index = 0; index < clicks.Count; index++)
            {
                if (clicks[index].Kind == 0 && clicks[index].Button == DetectorConstants.PrimaryButton)
                {
                    downs.Add(clicks[index]);
                }
            }

            List<KeySample> keyDowns = new List<KeySample>();
            for (int index = 0; index < keys.Count; index++)
            {
                if (keys[index].Kind == 0)
                {
                    keyDowns.Add(keys[index]);
                }
            }

            // Holds de clic: down seguido inmediatamente por up del mismo botón.
            List<double> clickHolds = new List<double>();
            for (int index = 0; index + 1 < clicks.Count; index++)
            {
                ClickSample down = clicks[index];
                ClickSample up = clicks[index + 1];
                if (down.Kind != 0 || up.Kind != 1 || down.Button != up.Button)
                {
                    continue;
                }
                double duration = up.T - down.T;
                if (duration >= 0.0 && duration <= DetectorConstants.MaxHoldMs)
                {
                    clickHolds.Add(duration);
                }
            }

            // Holds de tecla: sin condición de botón.
            List<double> keyHolds = new List<double>();
            for (int index = 0; index + 1 < keys.Count; index++)
            {
                KeySample down = keys[index];
                KeySample up = keys[index + 1];
                if (down.Kind != 0 || up.Kind != 1)
                {
                    continue;
                }
                double duration = up.T - down.T;
                if (duration >= 0.0 && duration <= DetectorConstants.MaxHoldMs)
                {
                    keyHolds.Add(duration);
                }
            }

            // Navegación: primer clic o salto de al menos 24 px respecto del anterior.
            List<ClickSample> navigation = new List<ClickSample>();
            for (int index = 0; index < downs.Count; index++)
            {
                ClickSample click = downs[index];
                if (index == 0
                    || Distance(click.X - downs[index - 1].X, click.Y - downs[index - 1].Y) >= 24.0)
                {
                    navigation.Add(click);
                }
            }

            Dictionary<string, double> metrics = new Dictionary<string, double>();
            Dictionary<string, double> volume = new Dictionary<string, double>();

            // warp: pares de moves con 0 < dt <= 24 ms.
            int pairs = 0;
            int jumps = 0;
            for (int index = 1; index < moves.Count; index++)
            {
                double dt = moves[index].T - moves[index - 1].T;
                if (!(dt > 0.0 && dt <= 24.0))
                {
                    continue;
                }
                pairs++;
                if (Distance(moves[index].X - moves[index - 1].X, moves[index].Y - moves[index - 1].Y) >= 180.0)
                {
                    jumps++;
                }
            }
            if (pairs >= 5)
            {
                metrics[MetricKeys.Warp] = Linear((double)jumps / pairs, 0.15, 0.6);
            }

            // noApproach: menos de 3 muestras cercanas en los 200 ms previos al clic.
            if (navigation.Count >= 4)
            {
                if (moves.Count == 0)
                {
                    metrics[MetricKeys.NoApproach] = 1.0;
                }
                else
                {
                    int missing = 0;
                    for (int clickIndex = 0; clickIndex < navigation.Count; clickIndex++)
                    {
                        ClickSample click = navigation[clickIndex];
                        int close = 0;
                        for (int moveIndex = 0; moveIndex < moves.Count; moveIndex++)
                        {
                            double dt = click.T - moves[moveIndex].T;
                            if (dt < 0.0)
                            {
                                break;
                            }
                            if (dt > 200.0)
                            {
                                continue;
                            }
                            if (Distance(moves[moveIndex].X - click.X, moves[moveIndex].Y - click.Y) <= 40.0)
                            {
                                close++;
                            }
                        }
                        if (close < 3)
                        {
                            missing++;
                        }
                    }
                    metrics[MetricKeys.NoApproach] = Linear((double)missing / navigation.Count, 0.3, 0.8);
                }
            }

            // hover: primera muestra a <= 16 px dentro de los 500 ms previos.
            if (navigation.Count >= 4 && moves.Count > 0)
            {
                List<double> dwells = new List<double>();
                for (int clickIndex = 0; clickIndex < navigation.Count; clickIndex++)
                {
                    ClickSample click = navigation[clickIndex];
                    for (int moveIndex = 0; moveIndex < moves.Count; moveIndex++)
                    {
                        double dt = click.T - moves[moveIndex].T;
                        if (dt < 0.0)
                        {
                            break;
                        }
                        if (dt > 500.0)
                        {
                            continue;
                        }
                        if (Distance(moves[moveIndex].X - click.X, moves[moveIndex].Y - click.Y) <= 16.0)
                        {
                            dwells.Add(dt);
                            break;
                        }
                    }
                }
                if (dwells.Count >= 3)
                {
                    metrics[MetricKeys.Hover] = 1.0 - Linear(Median(dwells), 40.0, 140.0);
                }
            }

            if (navigation.Count >= 4 && moves.Count > 0)
            {
                metrics[MetricKeys.Density] = 1.0 - Linear((double)moves.Count / navigation.Count, 3.0, 12.0);
            }

            // burst: máximo de downs en una ventana de 2000 ms.
            if (downs.Count >= 8)
            {
                int best = 0;
                int end = 0;
                for (int start = 0; start < downs.Count; start++)
                {
                    if (end < start)
                    {
                        end = start;
                    }
                    while (end < downs.Count && downs[end].T - downs[start].T <= 2000.0)
                    {
                        end++;
                    }
                    best = Math.Max(best, end - start);
                }
                metrics[MetricKeys.Burst] = Linear(best / 2.0, 2.5, 5.0);
            }

            List<double> clickTimes = new List<double>();
            for (int index = 0; index < downs.Count; index++)
            {
                clickTimes.Add(downs[index].T);
            }
            List<double> clickIntervals = Intervals(clickTimes);

            if (clickIntervals.Count >= 8)
            {
                double mu = Mean(clickIntervals);
                if (mu > 0.0 && mu <= 600.0)
                {
                    metrics[MetricKeys.Cadence] = 1.0 - Linear(Cv(clickIntervals), 0.08, 0.35);
                }
            }

            if (clickHolds.Count >= 5)
            {
                metrics[MetricKeys.ClickHold] = 1.0 - Linear(Median(clickHolds), 8.0, 45.0);
            }

            double clickRhythm;
            bool hasClickRhythm = TryFormulaRhythm(clickIntervals, out clickRhythm);
            if (hasClickRhythm)
            {
                metrics[MetricKeys.ClickRhythm] = clickRhythm;
            }

            List<double> keyTimes = new List<double>();
            for (int index = 0; index < keyDowns.Count; index++)
            {
                keyTimes.Add(keyDowns[index].T);
            }
            List<double> keyIntervals = Intervals(keyTimes);

            double keyRhythm;
            bool hasKeyRhythm = TryFormulaRhythm(keyIntervals, out keyRhythm);
            if (hasKeyRhythm)
            {
                metrics[MetricKeys.KeyRhythm] = keyRhythm;
            }

            if (keyHolds.Count >= 5)
            {
                int zero = 0;
                for (int index = 0; index < keyHolds.Count; index++)
                {
                    if (keyHolds[index] <= 5.0)
                    {
                        zero++;
                    }
                }
                metrics[MetricKeys.ZeroHold] = Linear((double)zero / keyHolds.Count, 0.3, 0.85);
                metrics[MetricKeys.KeyHold] = 1.0 - Linear(Median(keyHolds), 30.0, 70.0);
            }

            if (inputs.Count >= 3)
            {
                int pasted = 0;
                for (int index = 0; index < inputs.Count; index++)
                {
                    if (inputs[index].InputType == 1 || inputs[index].InputType == 2)
                    {
                        pasted++;
                    }
                }
                metrics[MetricKeys.Paste] = Linear((double)pasted / inputs.Count, 0.5, 0.9);
            }

            List<InputSample> inserts = new List<InputSample>();
            for (int index = 0; index < inputs.Count; index++)
            {
                if (inputs[index].InputType == 0 || inputs[index].InputType == 3)
                {
                    inserts.Add(inputs[index]);
                }
            }

            if (inserts.Count >= 3)
            {
                int orphan = 0;
                for (int insertIndex = 0; insertIndex < inserts.Count; insertIndex++)
                {
                    bool preceded = false;
                    for (int keyIndex = keyTimes.Count - 1; keyIndex >= 0; keyIndex--)
                    {
                        double dt = inserts[insertIndex].T - keyTimes[keyIndex];
                        if (dt < 0.0)
                        {
                            continue;
                        }
                        preceded = dt <= 1000.0;
                        break;
                    }
                    if (!preceded)
                    {
                        orphan++;
                    }
                }
                metrics[MetricKeys.OrphanText] = Linear((double)orphan / inserts.Count, 0.15, 0.7);
            }

            List<double> inputTimes = new List<double>();
            for (int index = 0; index < inputs.Count; index++)
            {
                inputTimes.Add(inputs[index].T);
            }
            List<double> inputIntervals = Intervals(inputTimes);
            double textRhythm;
            if (TryFormulaRhythm(inputIntervals, out textRhythm))
            {
                metrics[MetricKeys.TextRhythm] = textRhythm;
            }

            if (hasClickRhythm)
            {
                metrics[MetricKeys.ExactRhythm] = clickRhythm;
            }
            else if (hasKeyRhythm)
            {
                metrics[MetricKeys.ExactRhythm] = keyRhythm;
            }

            List<double> deltas = new List<double>();
            for (int index = 0; index < scrolls.Count; index++)
            {
                if (scrolls[index].Source == 0)
                {
                    deltas.Add(Math.Abs(scrolls[index].Dy));
                }
            }
            List<double> uniformityDeltas = deltas;
            if (uniformityDeltas.Count < 8)
            {
                // v1.1: sin wheel suficiente (arrastre táctil) manda document.
                uniformityDeltas = new List<double>();
                for (int index = 0; index < scrolls.Count; index++)
                {
                    if (scrolls[index].Source == 1)
                    {
                        uniformityDeltas.Add(Math.Abs(scrolls[index].Dy));
                    }
                }
            }
            if (uniformityDeltas.Count >= 8 && Mean(uniformityDeltas) > 0.0)
            {
                metrics[MetricKeys.ScrollUniformity] = 1.0 - Linear(Cv(uniformityDeltas), 0.08, 0.50);
            }

// --- canales v1.1: botones, discretos y ejes ---
            List<double> buttonDownTimes = new List<double>();
            for (int index = 0; index < buttons.Count; index++)
            {
                if (buttons[index].Kind == 0)
                {
                    buttonDownTimes.Add(buttons[index].T);
                }
            }
            double buttonRhythm;
            if (TryFormulaRhythm(Intervals(buttonDownTimes), out buttonRhythm))
            {
                metrics[MetricKeys.ButtonRhythm] = buttonRhythm;
            }

            List<double> buttonHolds = new List<double>();
            for (int index = 0; index + 1 < buttons.Count; index++)
            {
                ButtonSample down = buttons[index];
                ButtonSample up = buttons[index + 1];
                if (down.Kind != 0 || up.Kind != 1)
                {
                    continue;
                }
                double duration = up.T - down.T;
                if (duration >= 0.0 && duration <= DetectorConstants.MaxHoldMs)
                {
                    buttonHolds.Add(duration);
                }
            }
            if (buttonHolds.Count >= 5)
            {
                metrics[MetricKeys.ButtonHold] = 1.0 - Linear(Median(buttonHolds), 8.0, 45.0);
                int zeroButtons = 0;
                for (int index = 0; index < buttonHolds.Count; index++)
                {
                    if (buttonHolds[index] <= 5.0)
                    {
                        zeroButtons++;
                    }
                }
                metrics[MetricKeys.ZeroButtonHold] = Linear((double)zeroButtons / buttonHolds.Count, 0.3, 0.85);
            }

            List<double> discreteTimes = new List<double>();
            for (int index = 0; index < discretes.Count; index++)
            {
                discreteTimes.Add(discretes[index].T);
            }
            double discreteRhythm;
            if (TryFormulaRhythm(Intervals(discreteTimes), out discreteRhythm))
            {
                metrics[MetricKeys.DiscreteRhythm] = discreteRhythm;
            }
            if (discreteTimes.Count >= 8)
            {
                int best = 0;
                int end = 0;
                for (int start = 0; start < discreteTimes.Count; start++)
                {
                    if (end < start)
                    {
                        end = start;
                    }
                    while (end < discreteTimes.Count && discreteTimes[end] - discreteTimes[start] <= 2000.0)
                    {
                        end++;
                    }
                    if (end - start > best)
                    {
                        best = end - start;
                    }
                }
                metrics[MetricKeys.DiscreteBurst] = Linear(best / 2.0, 2.5, 5.0);
            }

            List<double> axisDiffs = new List<double>();
            for (int axisId = 0; axisId < 4; axisId++)
            {
                double previous = 0.0;
                bool hasPrevious = false;
                for (int index = 0; index < axes.Count; index++)
                {
                    if (axes[index].Axis != axisId)
                    {
                        continue;
                    }
                    if (hasPrevious)
                    {
                        axisDiffs.Add(Math.Abs(axes[index].Value - previous));
                    }
                    previous = axes[index].Value;
                    hasPrevious = true;
                }
            }
            if (axisDiffs.Count >= 8 && Mean(axisDiffs) > 0.0)
            {
                metrics[MetricKeys.AxisUniformity] = 1.0 - Linear(Cv(axisDiffs), 0.08, 0.50);
            }
            // --- desafío-respuesta v1.2 ---
            List<double> responseTimes = new List<double>();
            responseTimes.AddRange(buttonDownTimes);
            for (int index = 0; index < downs.Count; index++) responseTimes.Add(downs[index].T);
            for (int index = 0; index < keyDowns.Count; index++) responseTimes.Add(keyDowns[index].T);
            responseTimes.Sort();
            List<double> answeredRts = new List<double>();
            {
                int responseIndex = 0;
                for (int index = 0; index < challenges.Count; index++)
                {
                    double start = challenges[index].T;
                    while (responseIndex < responseTimes.Count && responseTimes[responseIndex] < start)
                    {
                        responseIndex++;
                    }
                    if (responseIndex < responseTimes.Count && responseTimes[responseIndex] <= start + 2000.0)
                    {
                        answeredRts.Add(responseTimes[responseIndex] - start);
                        responseIndex++;
                    }
                }
            }
            if (challenges.Count >= 4)
            {
                double unanswered = 1.0 - (double)answeredRts.Count / challenges.Count;
                double tooFast = 0.0;
                int fastCount = 0;
                for (int index = 0; index < answeredRts.Count; index++)
                {
                    if (answeredRts[index] < 80.0) fastCount++;
                }
                if (answeredRts.Count > 0) tooFast = (double)fastCount / answeredRts.Count;
                double cvComponent = answeredRts.Count >= 4
                    ? 1.0 - Linear(Cv(answeredRts), 0.08, 0.35)
                    : 0.0;
                metrics[MetricKeys.ChallengeRisk] = Clamp(
                    0.5 * Linear(unanswered, 0.1, 0.6)
                    + 0.3 * Linear(tooFast, 0.05, 0.5)
                    + 0.2 * cvComponent,
                    0.0, 1.0);
            }
            int globalEvents = moves.Count + clicks.Count + keys.Count + inputs.Count
                + buttons.Count + discretes.Count + challenges.Count;
            double trustedShare = -1.0;
            if (globalEvents >= 8)
            {
                int trusted = 0;
                for (int index = 0; index < moves.Count; index++)
                {
                    trusted += moves[index].Trusted;
                }
                for (int index = 0; index < clicks.Count; index++)
                {
                    trusted += clicks[index].Trusted;
                }
                for (int index = 0; index < keys.Count; index++)
                {
                    trusted += keys[index].Trusted;
                }
                for (int index = 0; index < inputs.Count; index++)
                {
                    trusted += inputs[index].Trusted;
                }
                for (int index = 0; index < buttons.Count; index++)
                {
                    trusted += buttons[index].Trusted;
                }
                for (int index = 0; index < discretes.Count; index++)
                {
                    trusted += discretes[index].Trusted;
                }
                for (int index = 0; index < challenges.Count; index++)
                {
                    trusted += challenges[index].Trusted;
                }
                trustedShare = (double)trusted / globalEvents;
                metrics[MetricKeys.Untrusted] = Linear(1.0 - trustedShare, 0.15, 0.7);
            }

            volume[VolumeKeys.Moves] = (double)moves.Count;
            volume[VolumeKeys.Downs] = (double)downs.Count;
            volume[VolumeKeys.KeyDowns] = (double)keyDowns.Count;
            volume[VolumeKeys.Inputs] = (double)inputs.Count;
            volume[VolumeKeys.WheelScrolls] = (double)deltas.Count;
            volume[VolumeKeys.Clicks] = (double)clicks.Count;
            volume[VolumeKeys.Keys] = (double)keys.Count;
            volume[VolumeKeys.GlobalEvents] = (double)globalEvents;
            volume[VolumeKeys.ClickIntervals] = (double)clickIntervals.Count;
            volume[VolumeKeys.Navigation] = (double)navigation.Count;
            volume[VolumeKeys.ButtonDowns] = (double)buttonDownTimes.Count;
            volume[VolumeKeys.DiscreteEvents] = (double)discretes.Count;
            volume[VolumeKeys.AxisSamples] = (double)axes.Count;
            volume[VolumeKeys.Challenges] = (double)challenges.Count;
            volume[VolumeKeys.Answered] = (double)answeredRts.Count;
            volume[VolumeKeys.TrustedShare] = trustedShare;

            return new MetricData(metrics, volume);
        }

        // ------------------------------------------------------------------ señales

        private static readonly WeightEntry[] MouseSignal =
        {
            new WeightEntry(MetricKeys.Warp, 0.45),
            new WeightEntry(MetricKeys.Hover, 0.30),
            new WeightEntry(MetricKeys.Density, 0.25)
        };

        private static readonly WeightEntry[] ClickSignal =
        {
            new WeightEntry(MetricKeys.Burst, 0.30),
            new WeightEntry(MetricKeys.Cadence, 0.25),
            new WeightEntry(MetricKeys.ClickHold, 0.20),
            new WeightEntry(MetricKeys.NoApproach, 0.25)
        };

        private static readonly WeightEntry[] KeyboardSignal =
        {
            new WeightEntry(MetricKeys.KeyRhythm, 0.22),
            new WeightEntry(MetricKeys.ZeroHold, 0.18),
            new WeightEntry(MetricKeys.KeyHold, 0.25),
            new WeightEntry(MetricKeys.OrphanText, 0.15),
            new WeightEntry(MetricKeys.Paste, 0.10),
            new WeightEntry(MetricKeys.TextRhythm, 0.10)
        };

        private static readonly WeightEntry[] ScrollSignal =
        {
            new WeightEntry(MetricKeys.ScrollUniformity, 1.0)
        };

        private static readonly WeightEntry[] GuardrailSignal =
        {
            new WeightEntry(MetricKeys.Untrusted, 1.0)
        };

        private static readonly WeightEntry[] DiscreteSignal =
        {
            new WeightEntry(MetricKeys.ButtonRhythm, 0.35),
            new WeightEntry(MetricKeys.ButtonHold, 0.20),
            new WeightEntry(MetricKeys.ZeroButtonHold, 0.15),
            new WeightEntry(MetricKeys.DiscreteRhythm, 0.20),
            new WeightEntry(MetricKeys.DiscreteBurst, 0.10)
        };

        private static readonly WeightEntry[] AnalogSignal =
        {
            new WeightEntry(MetricKeys.AxisUniformity, 1.0)
        };

        private static readonly WeightEntry[] ChallengeSignal =
        {
            new WeightEntry(MetricKeys.ChallengeRisk, 1.0)
        };

        private static readonly WeightEntry[] SkydiveWeights =
        {
            new WeightEntry(MetricKeys.Burst, 0.20),
            new WeightEntry(MetricKeys.Cadence, 0.14),
            new WeightEntry(MetricKeys.Warp, 0.18),
            new WeightEntry(MetricKeys.NoApproach, 0.14),
            new WeightEntry(MetricKeys.Hover, 0.14),
            new WeightEntry(MetricKeys.ClickHold, 0.10),
            new WeightEntry(MetricKeys.Density, 0.10)
        };

        private static readonly WeightEntry[] OsPointerWeights =
        {
            new WeightEntry(MetricKeys.Warp, 0.30),
            new WeightEntry(MetricKeys.NoApproach, 0.20),
            new WeightEntry(MetricKeys.Hover, 0.20),
            new WeightEntry(MetricKeys.ClickHold, 0.15),
            new WeightEntry(MetricKeys.Density, 0.15)
        };

        private static readonly WeightEntry[] OsKeyboardWeights =
        {
            new WeightEntry(MetricKeys.ZeroHold, 0.50),
            new WeightEntry(MetricKeys.ExactRhythm, 0.30),
            new WeightEntry(MetricKeys.OrphanText, 0.20)
        };

        private static readonly WeightEntry[] CdpWeights =
        {
            new WeightEntry(MetricKeys.Untrusted, 0.35),
            new WeightEntry(MetricKeys.ExactRhythm, 0.30),
            new WeightEntry(MetricKeys.NoApproach, 0.20),
            new WeightEntry(MetricKeys.ClickHold, 0.10),
            new WeightEntry(MetricKeys.ZeroHold, 0.05)
        };

        private static readonly WeightEntry[] CloudWeights =
        {
            new WeightEntry(MetricKeys.Untrusted, 0.25),
            new WeightEntry(MetricKeys.Paste, 0.30),
            new WeightEntry(MetricKeys.OrphanText, 0.20),
            new WeightEntry(MetricKeys.NoApproach, 0.15),
            new WeightEntry(MetricKeys.ExactRhythm, 0.10)
        };

        private static readonly WeightEntry[] TextWeights =
        {
            new WeightEntry(MetricKeys.OrphanText, 0.50),
            new WeightEntry(MetricKeys.Paste, 0.25),
            new WeightEntry(MetricKeys.TextRhythm, 0.25)
        };

        private static void AccumulateSignal(
            double value,
            bool present,
            double weight,
            ref double totalWeight,
            ref double accumulated)
        {
            if (!present)
            {
                return;
            }
            totalWeight += weight;
            accumulated += weight * value;
        }

        // ------------------------------------------------------------------ firmas

        private static double Combine(Dictionary<string, double> metrics, WeightEntry[] weights, int minStrong)
        {
            double total = 0.0;
            double accumulated = 0.0;
            int strong = 0;
            for (int index = 0; index < weights.Length; index++)
            {
                double value;
                if (!metrics.TryGetValue(weights[index].Name, out value))
                {
                    continue;
                }
                total += weights[index].Weight;
                accumulated += weights[index].Weight * value;
                if (value >= DetectorConstants.Strong)
                {
                    strong++;
                }
            }
            if (total <= 0.0)
            {
                return 0.0;
            }
            double baseValue = accumulated / total;
            double factor = Linear(strong, 1.0, Math.Max(2.0, minStrong));
            return Clamp(baseValue * factor, 0.0, 1.0);
        }

        private static readonly WeightEntry[] HeadlessWeights =
        {
            new WeightEntry(MetricKeys.ButtonRhythm, 0.30),
            new WeightEntry(MetricKeys.ZeroButtonHold, 0.25),
            new WeightEntry(MetricKeys.DiscreteRhythm, 0.25),
            new WeightEntry(MetricKeys.AxisUniformity, 0.20)
        };

        private static int SignatureOrder(string id)
        {
            for (int index = 0; index < DetectorConstants.SignatureIdOrder.Length; index++)
            {
                if (DetectorConstants.SignatureIdOrder[index] == id)
                {
                    return index;
                }
            }
            return DetectorConstants.SignatureIdOrder.Length;
        }

        private static int CompareSignatures(Signature left, Signature right)
        {
            int byRisk = right.Risk.CompareTo(left.Risk);
            if (byRisk != 0)
            {
                return byRisk;
            }
            return SignatureOrder(left.Id).CompareTo(SignatureOrder(right.Id));
        }

        private static List<Signature> BuildSignatures(
            Dictionary<string, double> metrics,
            Dictionary<string, double> volume)
        {
            List<Signature> found = new List<Signature>();

            double trusted = volume[VolumeKeys.TrustedShare];
            double downs = volume[VolumeKeys.Downs];
            double navigation = volume[VolumeKeys.Navigation];

            double units = downs
                + volume[VolumeKeys.KeyDowns]
                + volume[VolumeKeys.Inputs]
                + Math.Floor(volume[VolumeKeys.Moves] / 4.0)
                + volume[VolumeKeys.ButtonDowns]
                + volume[VolumeKeys.DiscreteEvents];
            double confidence = Clamp(units / 30.0, 0.0, 1.0);

            if (trusted >= 0.0
                && trusted >= 0.8
                && downs >= 10.0
                && navigation >= 4.0
                && metrics.ContainsKey(MetricKeys.Warp))
            {
                double risk = Combine(metrics, SkydiveWeights, 3);
                if (risk > 0.0)
                {
                    found.Add(new Signature("openai-skydive", risk, confidence));
                }
            }

            if (trusted >= 0.0 && trusted >= 0.8)
            {
                double pointer = Combine(metrics, OsPointerWeights, 2);
                double keyboard = Combine(metrics, OsKeyboardWeights, 2);
                double risk = Math.Max(pointer, keyboard);
                if (risk > 0.0)
                {
                    found.Add(new Signature("os-computer-use", risk, confidence));
                }
            }

            if (trusted >= 0.0
                && trusted <= 0.6
                && volume[VolumeKeys.GlobalEvents] >= 10.0)
            {
                double risk = Combine(metrics, CdpWeights, 2);
                if (risk > 0.0)
                {
                    found.Add(new Signature("cdp-automation", risk, confidence));
                }
            }

            if (trusted >= 0.0
                && trusted <= 0.7
                && (volume[VolumeKeys.Inputs] >= 3.0 || navigation >= 4.0))
            {
                double risk = Combine(metrics, CloudWeights, 2);
                if (risk > 0.0)
                {
                    found.Add(new Signature("cloud-browser-agent", risk, confidence));
                }
            }

            if (volume[VolumeKeys.Inputs] >= 3.0
                && volume[VolumeKeys.KeyDowns] <= volume[VolumeKeys.Inputs] * 0.3)
            {
                double risk = Combine(metrics, TextWeights, 2);
                if (risk > 0.0)
                {
                    found.Add(new Signature("llm-text-agent", risk, confidence));
                }
            }

            if (volume[VolumeKeys.ButtonDowns] + volume[VolumeKeys.DiscreteEvents] >= 8.0)
            {
                double risk = Combine(metrics, HeadlessWeights, 2);
                if (risk > 0.0)
                {
                    found.Add(new Signature("headless-input-agent", risk, confidence));
                }
            }

            double challengeRisk;
            if (volume[VolumeKeys.Challenges] >= 4.0
                && metrics.TryGetValue(MetricKeys.ChallengeRisk, out challengeRisk)
                && challengeRisk > 0.0)
            {
                found.Add(new Signature("challenge-evader", challengeRisk, confidence));
            }

            found.Sort(CompareSignatures);
            return found;
        }

        // ------------------------------------------------------------------ evaluación

        private void Prune(double cutoff)
        {
            _points.RemoveAll(delegate(PointerSample item) { return item.T < cutoff; });
            _clicks.RemoveAll(delegate(ClickSample item) { return item.T < cutoff; });
            _keys.RemoveAll(delegate(KeySample item) { return item.T < cutoff; });
            _scrolls.RemoveAll(delegate(ScrollSample item) { return item.T < cutoff; });
            _inputs.RemoveAll(delegate(InputSample item) { return item.T < cutoff; });
            _buttons.RemoveAll(delegate(ButtonSample item) { return item.T < cutoff; });
            _axes.RemoveAll(delegate(AxisSample item) { return item.T < cutoff; });
            _discretes.RemoveAll(delegate(DiscreteSample item) { return item.T < cutoff; });
            _challenges.RemoveAll(delegate(ChallengeSample item) { return item.T < cutoff; });
        }

        private Verdict CreateEmptyVerdict()
        {
            return new Verdict(
                DetectorConstants.StateMeasuring,
                0.0,
                0.0,
                0.0,
                null,
                0.0,
                new List<Signature>(),
                _rejected);
        }

        private static void TrackTime(double time, ref double minTime, ref double maxTime, ref bool hasTime)
        {
            if (!hasTime)
            {
                minTime = time;
                maxTime = time;
                hasTime = true;
                return;
            }
            if (time < minTime)
            {
                minTime = time;
            }
            if (time > maxTime)
            {
                maxTime = time;
            }
        }

        public Verdict Evaluate()
        {
            return Evaluate(double.NaN);
        }

        /// <summary>
        /// Evalúa con un reloj opcional. Si <paramref name="now"/> no es finito se usa
        /// el último tiempo observado. Nunca lanza por datos inválidos.
        /// </summary>
        public Verdict Evaluate(double now)
        {
            if (_integrityFailed)
            {
                _aiCounter = 0;
                _humanCounter = 0;
                _state = DetectorConstants.StateMeasuring;
                return CreateEmptyVerdict();
            }

            int totalSeen = _accepted + _rejected;
            if (_rejected >= 3 && _rejected * 2 > totalSeen)
            {
                _integrityFailed = true;
                _aiCounter = 0;
                _humanCounter = 0;
                _state = DetectorConstants.StateMeasuring;
                return CreateEmptyVerdict();
            }

            if (totalSeen == 0
                || (_points.Count == 0
                    && _clicks.Count == 0
                    && _keys.Count == 0
                    && _scrolls.Count == 0
                    && _inputs.Count == 0
                    && _buttons.Count == 0
                    && _axes.Count == 0
                    && _discretes.Count == 0
                    && _challenges.Count == 0))
            {
                return CreateEmptyVerdict();
            }

            if (IsFinite(now) && now < _lastTime - 5.0)
            {
                _integrityFailed = true;
                _state = DetectorConstants.StateMeasuring;
                return CreateEmptyVerdict();
            }

            double current = IsFinite(now) ? now : _lastTime;
            double cutoff = Math.Max(current, _lastTime) - _maxAgeMs;
            Prune(cutoff);

            double minTime = 0.0;
            double maxTime = 0.0;
            bool hasTime = false;
            for (int index = 0; index < _points.Count; index++)
            {
                TrackTime(_points[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _clicks.Count; index++)
            {
                TrackTime(_clicks[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _keys.Count; index++)
            {
                TrackTime(_keys[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _scrolls.Count; index++)
            {
                TrackTime(_scrolls[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _inputs.Count; index++)
            {
                TrackTime(_inputs[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _buttons.Count; index++)
            {
                TrackTime(_buttons[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _axes.Count; index++)
            {
                TrackTime(_axes[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _discretes.Count; index++)
            {
                TrackTime(_discretes[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            for (int index = 0; index < _challenges.Count; index++)
            {
                TrackTime(_challenges[index].T, ref minTime, ref maxTime, ref hasTime);
            }
            if (!hasTime)
            {
                return CreateEmptyVerdict();
            }
            double span = maxTime - minTime;

            MetricData data = ComputeMetrics();
            Dictionary<string, double> metrics = data.Metrics;
            Dictionary<string, double> volume = data.Volume;

            // Acumulación exacta: mouse, click, keyboard, scroll, guardrail.
            double totalWeight = 0.0;
            double accumulated = 0.0;
            double value;

            bool hasMouse = TryWeighted(metrics, MouseSignal, out value);
            AccumulateSignal(value, hasMouse, 0.28, ref totalWeight, ref accumulated);

            bool hasClick = TryWeighted(metrics, ClickSignal, out value);
            AccumulateSignal(value, hasClick, 0.30, ref totalWeight, ref accumulated);

            bool hasKeyboard = TryWeighted(metrics, KeyboardSignal, out value);
            AccumulateSignal(value, hasKeyboard, 0.24, ref totalWeight, ref accumulated);

            bool hasScroll = TryWeighted(metrics, ScrollSignal, out value);
            AccumulateSignal(value, hasScroll, 0.10, ref totalWeight, ref accumulated);

            bool hasGuardrail = TryWeighted(metrics, GuardrailSignal, out value);
            AccumulateSignal(value, hasGuardrail, 0.08, ref totalWeight, ref accumulated);

            bool hasDiscrete = TryWeighted(metrics, DiscreteSignal, out value);
            AccumulateSignal(value, hasDiscrete, 0.12, ref totalWeight, ref accumulated);

            bool hasAnalog = TryWeighted(metrics, AnalogSignal, out value);
            AccumulateSignal(value, hasAnalog, 0.08, ref totalWeight, ref accumulated);

            bool hasChallenge = TryWeighted(metrics, ChallengeSignal, out value);
            AccumulateSignal(value, hasChallenge, 0.10, ref totalWeight, ref accumulated);

            double score = totalWeight > 0.0 ? Clamp(accumulated / totalWeight, 0.0, 1.0) : 0.0;

            double units = 2.0 * volume[VolumeKeys.Downs]
                + volume[VolumeKeys.ClickIntervals]
                + volume[VolumeKeys.KeyDowns]
                + volume[VolumeKeys.Inputs]
                + volume[VolumeKeys.WheelScrolls]
                + volume[VolumeKeys.Moves] / 5.0
                + volume[VolumeKeys.ButtonDowns]
                + volume[VolumeKeys.DiscreteEvents]
                + volume[VolumeKeys.AxisSamples] / 10.0
                + volume[VolumeKeys.Answered];
            double confidence = Clamp(units / 60.0, 0.0, 1.0);

            List<Signature> signatures = BuildSignatures(metrics, volume);
            if (_replaySuspected)
            {
                signatures.Insert(0, new Signature("replay-attack", 1.0, 1.0));
            }
            Signature top = signatures.Count > 0 ? signatures[0] : null;

            if (_replaySuspected)
            {
                _aiCounter = 0;
                _humanCounter = 0;
                _state = DetectorConstants.StateMeasuring;
            }
            else if (confidence < DetectorConstants.EvidenceMin)
            {
                _aiCounter = 0;
                _humanCounter = 0;
                _state = DetectorConstants.StateMeasuring;
            }
            else if (_decisiveSignatures && top != null && top.Risk >= DetectorConstants.Decisive)
            {
                _state = DetectorConstants.StateAi;
                _aiCounter = _confirmations;
                _humanCounter = 0;
            }
            else
            {
                if (score >= DetectorConstants.AiMin)
                {
                    _aiCounter++;
                    _humanCounter = 0;
                }
                else if (score <= DetectorConstants.HumanMax
                    && confidence >= DetectorConstants.HumanEvidenceMin
                    && span >= DetectorConstants.HumanSpanMs)
                {
                    _humanCounter++;
                    _aiCounter = 0;
                }
                else
                {
                    _aiCounter = 0;
                    _humanCounter = 0;
                }

                if (_aiCounter >= _confirmations)
                {
                    _state = DetectorConstants.StateAi;
                }
                else if (_humanCounter >= _confirmations)
                {
                    _state = DetectorConstants.StateHuman;
                }
                else if (_state != DetectorConstants.StateAi && _state != DetectorConstants.StateHuman)
                {
                    _state = DetectorConstants.StateMeasuring;
                }
            }

            return new Verdict(
                _state,
                score,
                confidence,
                span,
                top != null ? top.Id : null,
                top != null ? top.Risk : 0.0,
                signatures,
                _rejected);
        }

        public void Reset()
        {
            _points.Clear();
            _clicks.Clear();
            _keys.Clear();
            _scrolls.Clear();
            _inputs.Clear();
            _buttons.Clear();
            _axes.Clear();
            _discretes.Clear();
            _challenges.Clear();
            _exactKeys.Clear();
            _exactClicks.Clear();
            _feedLog.Clear();
            _streamHash = 14695981039346656037UL;
            _windowHash = 14695981039346656037UL;
            _windowCount = 0;
            _windowFirst = null;
            _windowVaried = false;
            _replaySuspected = false;
            _sensitiveOmitted = 0;
            _seq = 0;
            for (int seenIndex = 0; seenIndex < _seenBuffers.Length; seenIndex++)
            {
                _seenBuffers[seenIndex] = false;
            }
            // Las huellas de replay SOBREVIVEN al reset (anti-replay).
            _lastTime = 0.0;
            for (int index = 0; index < _last.Length; index++)
            {
                _last[index] = 0.0;
            }
            _accepted = 0;
            _rejected = 0;
            _rollbacks = 0;
            _integrityFailed = false;
            _aiCounter = 0;
            _humanCounter = 0;
            _state = DetectorConstants.StateMeasuring;
        }

        // ------------------------------------------------------------------ inspección

        public int PointBufferCount
        {
            get { return _points.Count; }
        }

        public int ClickBufferCount
        {
            get { return _clicks.Count; }
        }

        public int KeyBufferCount
        {
            get { return _keys.Count; }
        }

        public int ScrollBufferCount
        {
            get { return _scrolls.Count; }
        }

        public int InputBufferCount
        {
            get { return _inputs.Count; }
        }

        public int ButtonBufferCount
        {
            get { return _buttons.Count; }
        }

        public int AxisBufferCount
        {
            get { return _axes.Count; }
        }

        public int DiscreteBufferCount
        {
            get { return _discretes.Count; }
        }

        /// <summary>Copia de las muestras de puntero retenidas (solo números).</summary>
        public List<PointerSample> GetRecentPoints()
        {
            return new List<PointerSample>(_points);
        }

        public List<ClickSample> GetRecentClicks()
        {
            return new List<ClickSample>(_clicks);
        }

        public List<KeySample> GetRecentKeys()
        {
            return new List<KeySample>(_keys);
        }

        public List<ScrollSample> GetRecentScrolls()
        {
            return new List<ScrollSample>(_scrolls);
        }

        public List<InputSample> GetRecentInputs()
        {
            return new List<InputSample>(_inputs);
        }

        public List<ButtonSample> GetRecentButtons()
        {
            return new List<ButtonSample>(_buttons);
        }

        public List<AxisSample> GetRecentAxes()
        {
            return new List<AxisSample>(_axes);
        }

        public List<DiscreteSample> GetRecentDiscretes()
        {
            return new List<DiscreteSample>(_discretes);
        }
    }
}
