using System;
using System.Collections.Generic;
using System.Globalization;
using System.Reflection;
using IsThatAnAi;

internal static class Program
{
    private static int _assertions;
    private static int _failures;

    private static int Main()
    {
        Console.WriteLine("Conformidad C# - is-that-an-ai native v1");
        Console.WriteLine("Artefacto consumido: IsThatAnAi.dll (solo API publica)");
        Console.WriteLine("-----------------------------------------------------");

        Run("vectores publicados", PublishedVectors);
        Run("perfil human", HumanTest);
        Run("perfil bot", BotTest);
        Run("perfil skydive", SkydiveTest);
        Run("perfil hostile", HostileTest);
        Run("evidencia insuficiente", InsufficientTest);
        Run("confirmaciones", ConfirmationsTest);
        Run("rollback de reloj", ClockRollbackTest);
        Run("buffers acotados", BoundedBuffersTest);
        Run("config acotada", ConfigClampTest);
        Run("ingesta numerica", IngestionTest);
        Run("trusted normalizado", TrustedNormalizationTest);
        Run("rollback por buffer", BufferRollbackTest);
        Run("integridad por rechazos", RejectedRatioTest);
        Run("fail closed", FailClosedTest);
        Run("firma decisiva opt-in", DecisiveOptInTest);
        Run("instancias independientes", IndependentInstancesTest);
        Run("sin textos en la API", NumericApiTest);
        Run("determinismo", DeterminismTest);
        Run("perfil touchHuman", TouchHumanTest);
        Run("perfil touchBot", TouchBotTest);
        Run("perfil cliAgent", CliAgentTest);
        Run("perfil gamepadBot", GamepadBotTest);
        Run("perfil sensorHuman", SensorHumanTest);
        Run("canales v1.1 invalidos y acotados", V11ChannelsTest);
        Run("perfil fastHumanKeys", FastHumanKeysTest);
        Run("perfil proGamerButtons", ProGamerButtonsTest);
        Run("perfil slowSwitchHuman", SlowSwitchHumanTest);
        Run("perfil pollBotExtreme", PollBotExtremeTest);
        Run("perfil challengeHuman", ChallengeHumanTest);
        Run("perfil challengeIgnored", ChallengeIgnoredTest);
        Run("perfil replayAttack", ReplayAttackTest);
        Run("perfil maxExactKeys", MaxExactKeysTest);
        Run("perfil maxModeLong", MaxModeLongTest);
        Run("max mode etica minima", MaxModeEthicsTest);

        Console.WriteLine();
        Console.WriteLine("Aserciones ejecutadas: " + _assertions.ToString(CultureInfo.InvariantCulture));
        Console.WriteLine("Fallos: " + _failures.ToString(CultureInfo.InvariantCulture));
        if (_failures == 0)
        {
            Console.WriteLine("RESULTADO: TODAS LAS PRUEBAS PASARON");
            return 0;
        }
        Console.WriteLine("RESULTADO: PRUEBAS FALLIDAS");
        return 1;
    }

    // ------------------------------------------------------------------ arnes

    private static void Run(string name, Action test)
    {
        Console.WriteLine();
        Console.WriteLine("== " + name + " ==");
        try
        {
            test();
        }
        catch (Exception error)
        {
            _failures++;
            Console.WriteLine("  FAIL excepcion no controlada: " + error.GetType().Name + ": " + error.Message);
        }
    }

    private static void Check(string description, bool condition)
    {
        _assertions++;
        if (condition)
        {
            Console.WriteLine("  PASS " + description);
        }
        else
        {
            _failures++;
            Console.WriteLine("  FAIL " + description);
        }
    }

    private static void CheckEqual<T>(string description, T actual, T expected)
    {
        _assertions++;
        if (EqualityComparer<T>.Default.Equals(actual, expected))
        {
            Console.WriteLine("  PASS " + description + " = " + actual);
        }
        else
        {
            _failures++;
            Console.WriteLine("  FAIL " + description + ": " + actual + " != " + expected);
        }
    }

    private static void CheckClose(string description, double actual, double expected)
    {
        _assertions++;
        bool ok = !double.IsNaN(actual)
            && !double.IsInfinity(actual)
            && Math.Abs(actual - expected) <= 1e-9;
        if (ok)
        {
            Console.WriteLine("  PASS " + description + " = " + Format(actual));
        }
        else
        {
            _failures++;
            Console.WriteLine("  FAIL " + description + ": " + Format(actual) + " != " + Format(expected));
        }
    }

    private static string Format(double value)
    {
        return value.ToString("R", CultureInfo.InvariantCulture);
    }

    private static string DescribeSignatures(List<Signature> signatures)
    {
        List<string> parts = new List<string>();
        for (int index = 0; index < signatures.Count; index++)
        {
            parts.Add(signatures[index].Id + "@" + Format(signatures[index].Risk));
        }
        return "[" + string.Join(", ", parts.ToArray()) + "]";
    }

    private static void PrintVector(string name, Verdict verdict)
    {
        Console.WriteLine("  vector " + name
            + ": state=" + verdict.State
            + " score=" + Format(verdict.Score)
            + " confidence=" + Format(verdict.Confidence)
            + " span=" + Format(verdict.SpanMs)
            + " signature=" + (verdict.Signature == null ? "<none>" : verdict.Signature)
            + " risk=" + Format(verdict.SignatureRisk)
            + " signatures=" + DescribeSignatures(verdict.Signatures)
            + " rejected=" + verdict.Rejected.ToString(CultureInfo.InvariantCulture));
    }

    // ------------------------------------------------------------------ perfiles

    private static readonly int[] HumanJitter =
    {
        0, 90, -40, 120, -70, 40, 150, -30, 80, 10, -90, 60
    };

    private static Detector HumanProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 12; index++)
        {
            double x = 100.0 + (index % 5) * 150.0;
            double y = 120.0 + (index % 4) * 140.0;
            double clickT = 900.0 + index * 700.0 + HumanJitter[index];
            for (int step = 0; step < 80; step++)
            {
                double offset;
                double t;
                if (step < 50)
                {
                    offset = 500.0 - step * 9.8;
                    t = clickT - 320.0 + step * 4.0;
                }
                else
                {
                    offset = 16.0 - (step - 50) * 0.55;
                    t = clickT - 120.0 + (step - 50) * 3.4;
                }
                detector.FeedPointer(x + offset, y, t, 0, 0, 1);
            }
            detector.FeedClick(x, y, clickT, 0, 0, 1);
            detector.FeedClick(x, y, clickT + 70.0 + (index % 4) * 15.0, 1, 0, 1);
        }

        double keyT = 2500.0;
        for (int index = 0; index < 40; index++)
        {
            detector.FeedKey(keyT, 0, 0, 1);
            if (index < 20)
            {
                detector.FeedInput(keyT + 10.0, 0, 1);
            }
            detector.FeedKey(keyT + 70.0 + (index % 5) * 12.0, 1, 0, 1);
            keyT += 120.0 + (index * 23) % 80;
        }

        double scrollT = 6000.0;
        for (int index = 0; index < 20; index++)
        {
            double dy = index % 2 == 0
                ? 40.0 + (index * 31) % 20
                : 400.0 + (index * 97) % 200;
            detector.FeedScroll(0.0, dy, scrollT + index * 300.0, 1, 0);
        }
        return detector;
    }

    private static Detector BotProfile(int confirmations)
    {
        Detector detector = new Detector(new Config { Confirmations = confirmations });
        for (int index = 0; index < 20; index++)
        {
            double x = 100.0 + (index % 4) * 200.0;
            double y = 200.0;
            double clickT = 200.0 + index * 200.0;
            for (int step = 0; step < 8; step++)
            {
                double offset = 300.0 * (1.0 - step / 7.0);
                detector.FeedPointer(x + offset, y, clickT - 200.0 + step * 25.0, 0, 0, 1);
            }
            detector.FeedClick(x, y, clickT, 0, 0, 1);
            detector.FeedClick(x, y, clickT + 15.0, 1, 0, 1);
        }

        double keyT = 1000.0;
        for (int index = 0; index < 40; index++)
        {
            detector.FeedKey(keyT, 0, 0, 1);
            detector.FeedInput(keyT + 10.0, 0, 1);
            detector.FeedKey(keyT + 15.0, 1, 0, 1);
            keyT += 80.0;
        }

        for (int index = 0; index < 20; index++)
        {
            detector.FeedScroll(0.0, 100.0, 5000.0 + index * 100.0, 1, 0);
        }
        return detector;
    }

    private static Detector SkydiveProfile(int confirmations, bool decisive)
    {
        Detector detector = new Detector(new Config
        {
            Confirmations = confirmations,
            DecisiveSignatures = decisive
        });
        for (int index = 0; index < 14; index++)
        {
            double x = 120.0 + (index % 5) * 180.0;
            double y = 140.0 + (index % 4) * 160.0;
            double clickT = 200.0 + index * 200.0 + (index % 3) * 4.0;
            detector.FeedPointer(x + 300.0, y, clickT - 24.0, 0, 0, 1);
            detector.FeedPointer(x, y, clickT - 10.0, 0, 0, 1);
            detector.FeedClick(x, y, clickT, 0, 0, 1);
            detector.FeedClick(x, y, clickT + 2.0, 1, 0, 1);
        }
        return detector;
    }

    private static Detector HostileProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        detector.FeedPointer(double.NaN, 0.0, 10.0, 0, 0, 1);
        detector.FeedPointer(0.0, double.PositiveInfinity, 10.0, 0, 0, 1);
        detector.FeedPointer(0.0, 0.0, -5.0, 0, 0, 1);
        detector.FeedClick(double.NaN, 0.0, 10.0, 0, 0, 1);
        detector.FeedClick(0.0, 0.0, double.PositiveInfinity, 0, 0, 1);
        detector.FeedKey(-1.0, 0, 0, 1);
        detector.FeedScroll(0.0, 0.0, -3.0, 1, 0);
        for (int index = 0; index < 3; index++)
        {
            detector.FeedKey(1000.0 - index * 20.0, 0, 0, 1);
            detector.FeedKey(2000.0 - index * 50.0, 1, 0, 1);
        }
        return detector;
    }

    private static void FastHumanKeysTest()
    {
        Verdict verdict = FastHumanKeysProfile().Evaluate();
        PrintVector("fastHumanKeys", verdict);
        CheckEqual("fastHumanKeys.state", verdict.State, "human");
        CheckClose("fastHumanKeys.score", verdict.Score, 0.17768425567191762);
        CheckClose("fastHumanKeys.confidence", verdict.Confidence, 1.0);
    }

    private static void ProGamerButtonsTest()
    {
        Verdict verdict = ProGamerButtonsProfile().Evaluate();
        PrintVector("proGamerButtons", verdict);
        CheckEqual("proGamerButtons.state", verdict.State, "human");
        CheckClose("proGamerButtons.score", verdict.Score, 0.10836247192900547);
        CheckClose("proGamerButtons.confidence", verdict.Confidence, 0.7666666666666667);
    }

    private static void SlowSwitchHumanTest()
    {
        Verdict verdict = SlowSwitchHumanProfile().Evaluate();
        PrintVector("slowSwitchHuman", verdict);
        CheckEqual("slowSwitchHuman.state", verdict.State, "human");
        CheckClose("slowSwitchHuman.score", verdict.Score, 0.0);
        CheckClose("slowSwitchHuman.confidence", verdict.Confidence, 0.64);
        CheckEqual("slowSwitchHuman.signatures", verdict.Signatures.Count, 0);
    }

    private static void PollBotExtremeTest()
    {
        Verdict verdict = PollBotExtremeProfile().Evaluate();
        PrintVector("pollBotExtreme", verdict);
        CheckEqual("pollBotExtreme.state", verdict.State, "ai");
        CheckClose("pollBotExtreme.score", verdict.Score, 0.7142857142857143);
        CheckEqual("pollBotExtreme.signature", verdict.Signature, "headless-input-agent");
        CheckClose("pollBotExtreme.signatureRisk", verdict.SignatureRisk, 1.0);
    }
    private static Detector ChallengeHumanProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        double[] rts = new double[] { 210.0, 260.0, 190.0, 240.0, 205.0, 275.0, 225.0, 195.0 };
        for (int index = 0; index < 8; index++)
        {
            double start = 1000.0 + index * 1800.0;
            detector.FeedChallenge(start, index % 4, 1);
            detector.FeedButton(start + rts[index], 0, 0, 1);
            detector.FeedButton(start + rts[index] + 90.0, 1, 0, 1);
        }
        double t = 1200.0;
        for (int index = 0; index < 30; index++)
        {
            detector.FeedDiscrete(t, index % 4, 1);
            t += 90.0 + ((index * 37 + 11) % 430);
        }
        for (int index = 0; index < 120; index++)
        {
            double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
            detector.FeedAxis(1000.0 + index * 100.0, 0, wobble, 1);
        }
        return detector;
    }

    private static Detector ChallengeIgnoredProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 8; index++)
        {
            detector.FeedChallenge(1000.0 + index * 1800.0, index % 4, 1);
        }
        double t = 1200.0;
        for (int index = 0; index < 30; index++)
        {
            detector.FeedDiscrete(t, index % 4, 1);
            t += 90.0 + ((index * 37 + 11) % 430);
        }
        for (int index = 0; index < 120; index++)
        {
            double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
            detector.FeedAxis(1000.0 + index * 100.0, 0, wobble, 1);
        }
        return detector;
    }

    private static void FeedReplaySequence(Detector detector, double offset)
    {
        for (int index = 0; index < 16; index++)
        {
            double t = offset + index * 300.0;
            double x = 100.0 + (index * 10) % 300;
            detector.FeedClick(x, 200.0, t, 0, 0, 1);
            detector.FeedClick(x, 200.0, t + 12.0, 1, 0, 1);
            detector.FeedKey(t + 120.0, 0, index % 8, 1);
            detector.FeedButton(t + 180.0, 0, index % 5, 1);
            detector.FeedButton(t + 240.0, 1, index % 5, 1);
        }
    }

    private static Detector ReplayAttackProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1, MaxAgeMs = 120000.0 });
        FeedReplaySequence(detector, 1000.0);
        FeedReplaySequence(detector, 11000.0);
        FeedReplaySequence(detector, 21000.0);
        return detector;
    }

    private static Detector MaxExactKeysProfile()
    {
        Detector detector = new Detector(new Config
        {
            Confirmations = 1,
            MaxMode = true,
            MaxModeEthicsAck = true
        });
        double t = 1000.0;
        for (int index = 0; index < 40; index++)
        {
            double gap = 120.0 + ((index * 23) % 80);
            double hold = 70.0 + (index % 5) * 12.0;
            detector.FeedKeyExact(t, 0, 30 + (index % 40), 0, 1, false);
            if (index % 2 == 0)
            {
                detector.FeedInput(t + 10.0, 0, 1);
            }
            detector.FeedKeyExact(t + hold, 1, 30 + (index % 40), 0, 1, false);
            t += gap;
        }
        for (int index = 0; index < 4; index++)
        {
            detector.FeedKeyExact(t, 0, 999, 7, 1, true);
            detector.FeedKeyExact(t + 80.0, 1, 999, 7, 1, true);
            t += 300.0;
        }
        return detector;
    }

    private static Detector MaxModeLongProfile()
    {
        Detector detector = new Detector(new Config
        {
            Confirmations = 1,
            MaxMode = true,
            MaxModeEthicsAck = true
        });
        double t = 1000.0;
        for (int index = 0; index < 6000; index++)
        {
            detector.FeedPointer(100.0 + ((index * 37) % 401), 200.0, t, 0, 0, 1);
            t += 2.0 + (index % 3);
        }
        for (int index = 0; index < 12; index++)
        {
            double clickT = 2000.0 + index * 900.0 + (index * 37) % 200;
            detector.FeedClick(300.0, 200.0, clickT, 0, 0, 1);
            detector.FeedClick(300.0, 200.0, clickT + 85.0, 1, 0, 1);
        }
        return detector;
    }
    private static void ChallengeHumanTest()
    {
        Verdict verdict = ChallengeHumanProfile().Evaluate();
        PrintVector("challengeHuman", verdict);
        CheckEqual("challengeHuman.state", verdict.State, "human");
        CheckClose("challengeHuman.score", verdict.Score, 0.08202031293442746);
        CheckEqual("challengeHuman.signature", verdict.Signature, "challenge-evader");
        CheckClose("challengeHuman.signatureRisk", verdict.SignatureRisk, 0.16398488145851667);
    }

    private static void ChallengeIgnoredTest()
    {
        Verdict verdict = ChallengeIgnoredProfile().Evaluate();
        PrintVector("challengeIgnored", verdict);
        CheckEqual("challengeIgnored.signature", verdict.Signature, "challenge-evader");
        CheckClose("challengeIgnored.signatureRisk", verdict.SignatureRisk, 0.5);
    }

    private static void ReplayAttackTest()
    {
        Verdict verdict = ReplayAttackProfile().Evaluate();
        PrintVector("replayAttack", verdict);
        CheckEqual("replayAttack.state", verdict.State, "measuring");
        CheckEqual("replayAttack.signature", verdict.Signature, "replay-attack");
        CheckClose("replayAttack.signatureRisk", verdict.SignatureRisk, 1.0);
        CheckClose("replayAttack.score", verdict.Score, 0.5666910153396639);
    }

    private static void MaxExactKeysTest()
    {
        Detector detector = MaxExactKeysProfile();
        Verdict verdict = detector.Evaluate();
        PrintVector("maxExactKeys", verdict);
        CheckEqual("maxExactKeys.state", verdict.State, "human");
        CheckClose("maxExactKeys.score", verdict.Score, 0.05114177093410451);
        string report = detector.DebugReport();
        Check("maxExactKeys.report.maxMode", report.Contains("\"maxMode\":true"));
        Check("maxExactKeys.report.noSensitiveKey", !report.Contains("\"key\":999"));
        Check("maxExactKeys.report.sensitiveOmitted", report.Contains("\"sensitiveOmitted\":8"));
        Check("maxExactKeys.report.auditEnabled", report.Contains("max_mode_enabled"));
        Check("maxExactKeys.report.auditExported", report.Contains("report_exported"));
        detector.ClearMaxTrace();
        Check("maxExactKeys.cleared", detector.DebugReport().Contains("\"exactKeys\":[]"));
    }

    private static void MaxModeLongTest()
    {
        Detector detector = MaxModeLongProfile();
        Verdict verdict = detector.Evaluate();
        PrintVector("maxModeLong", verdict);
        CheckEqual("maxModeLong.state", verdict.State, "human");
        CheckClose("maxModeLong.score", verdict.Score, 0.0);
        Check("maxModeLong.retainsBeyondRegular", detector.PointBufferCount > 4096);
    }

    private static void MaxModeEthicsTest()
    {
        Detector denied = new Detector(new Config { Confirmations = 1, MaxMode = true });
        Check("maxEthics.deniedByDefault", !denied.MaxMode);
        Check("maxEthics.setDeniedWithoutAck", !denied.SetMaxMode(true, false));
        denied.FeedKeyExact(1000.0, 0, 42, 0, 1, false);
        string deniedReport = denied.DebugReport();
        Check("maxEthics.reportOff", deniedReport.Contains("\"maxMode\":false"));
        Check("maxEthics.exactEmpty", deniedReport.Contains("\"exactKeys\":[]"));
        Check("maxEthics.auditDenied", deniedReport.Contains("max_mode_denied"));
        Check("maxEthics.setWithAck", denied.SetMaxMode(true, true));
        denied.FeedKeyExact(1100.0, 0, 42, 0, 1, false);
        Check("maxEthics.exactAfterAck", denied.DebugReport().Contains("\"key\":42"));
    }
private static Detector TouchHumanProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 12; index++)
        {
            double x = 100.0 + (index % 5) * 150.0;
            double y = 120.0 + (index % 4) * 140.0;
            double clickT = 900.0 + index * 700.0 + HumanJitter[index];
            for (int step = 0; step < 80; step++)
            {
                double offset;
                double t;
                if (step < 50)
                {
                    offset = 500.0 - step * 9.8;
                    t = clickT - 320.0 + step * 4.0;
                }
                else
                {
                    offset = 16.0 - (step - 50) * 0.55;
                    t = clickT - 120.0 + (step - 50) * 3.4;
                }
                detector.FeedPointer(x + offset, y, t, 0, 2, 1);
            }
            detector.FeedClick(x, y, clickT, 0, 0, 1);
            detector.FeedClick(x, y, clickT + 70.0 + (index % 4) * 15.0, 1, 0, 1);
        }

        double keyT = 2500.0;
        for (int index = 0; index < 40; index++)
        {
            detector.FeedKey(keyT, 0, 0, 1);
            if (index < 20)
            {
                detector.FeedInput(keyT + 10.0, 0, 1);
            }
            detector.FeedKey(keyT + 70.0 + (index % 5) * 12.0, 1, 0, 1);
            keyT += 120.0 + (index * 23) % 80;
        }

        double scrollT = 6000.0;
        for (int index = 0; index < 20; index++)
        {
            double dy = index % 2 == 0
                ? 40.0 + (index * 31) % 20
                : 400.0 + (index * 97) % 200;
            detector.FeedScroll(0.0, dy, scrollT + index * 300.0, 1, 0);
        }
        return detector;
    }

    private static Detector TouchBotProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 20; index++)
        {
            double x = 100.0 + (index % 4) * 200.0;
            double y = 200.0;
            double clickT = 200.0 + index * 200.0;
            detector.FeedPointer(x + 300.0, y, clickT - 24.0, 0, 2, 1);
            detector.FeedPointer(x, y, clickT - 10.0, 0, 2, 1);
            detector.FeedClick(x, y, clickT, 0, 0, 1);
            detector.FeedClick(x, y, clickT + 15.0, 1, 0, 1);
        }
        return detector;
    }

    private static Detector CliAgentProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 40; index++)
        {
            detector.FeedInput(1000.0 + index * 50.0, 0, 1);
        }
        return detector;
    }

    private static Detector GamepadBotProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 30; index++)
        {
            double downT = 1000.0 + index * 150.0;
            detector.FeedButton(downT, 0, 0, 1);
            detector.FeedButton(downT + 3.0, 1, 0, 1);
        }
        for (int index = 0; index < 200; index++)
        {
            detector.FeedAxis(1000.0 + index * 16.0, 0, index * 0.01, 1);
        }
        return detector;
    }

    private static Detector SensorHumanProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        double t = 1000.0;
        for (int index = 0; index < 30; index++)
        {
            detector.FeedDiscrete(t, index % 4, 1);
            t += 90.0 + ((index * 37 + 11) % 430);
        }
        t = 1200.0;
        for (int index = 0; index < 12; index++)
        {
            detector.FeedButton(t, 0, 0, 1);
            detector.FeedButton(t + 70.0 + (index * 13) % 50, 1, 0, 1);
            t += 260.0 + ((index * 41) % 300);
        }
        for (int index = 0; index < 120; index++)
        {
            double wobble = ((index * 7) % 9) * 0.11 + ((index * 3) % 5) * 0.17;
            detector.FeedAxis(1000.0 + index * 40.0, 0, wobble, 1);
        }
        return detector;
    }
    // ------------------------------------------------------------------ pruebas

    private static void PublishedVectors()
    {
        Console.WriteLine("  human    esperado: human score=0.05024937404049376 confidence=1 span=11120");
        Console.WriteLine("  bot      esperado: ai score=0.5820143052143052 confidence=1 top=os-computer-use risk=0.5546975546975547");
        Console.WriteLine("  skydive  esperado: ai score=0.8787878787878789 confidence=0.7766666666666667 top=openai-skydive risk=1");
        Console.WriteLine("  hostile  esperado: measuring score=0 confidence=0 rejected=11");
        Console.WriteLine("  insuf.   esperado: measuring score=0 confidence=0");

        CheckEqual("catalogo[0]", DetectorConstants.SignatureIds[0], "openai-skydive");
        CheckEqual("catalogo[1]", DetectorConstants.SignatureIds[1], "os-computer-use");
        CheckEqual("catalogo[2]", DetectorConstants.SignatureIds[2], "cdp-automation");
        CheckEqual("catalogo[3]", DetectorConstants.SignatureIds[3], "cloud-browser-agent");
        CheckEqual("catalogo[4]", DetectorConstants.SignatureIds[4], "llm-text-agent");
        Check("catalogo de solo lectura", DetectorConstants.SignatureIds.IsReadOnly);
        CheckEqual("HUMAN_MAX", DetectorConstants.HumanMax, 0.22);
        CheckEqual("AI_MIN", DetectorConstants.AiMin, 0.45);
        CheckEqual("EVIDENCE_MIN", DetectorConstants.EvidenceMin, 0.35);
        CheckEqual("HUMAN_EVIDENCE_MIN", DetectorConstants.HumanEvidenceMin, 0.50);
        CheckEqual("HUMAN_SPAN_MS", DetectorConstants.HumanSpanMs, 1500.0);
        CheckEqual("DECISIVE", DetectorConstants.Decisive, 0.80);
        CheckEqual("STRONG", DetectorConstants.Strong, 0.60);
    }

    private static void HumanTest()
    {
        Verdict verdict = HumanProfile().Evaluate();
        PrintVector("human", verdict);
        CheckEqual("human.state", verdict.State, "human");
        CheckClose("human.score", verdict.Score, 0.05024937404049376);
        CheckClose("human.confidence", verdict.Confidence, 1.0);
        CheckClose("human.spanMs", verdict.SpanMs, 11120.0);
        CheckEqual("human.signatures", verdict.Signatures.Count, 0);
        CheckEqual("human.signature", verdict.Signature, null);
        CheckClose("human.signatureRisk", verdict.SignatureRisk, 0.0);
        CheckEqual("human.rejected", verdict.Rejected, 0);
    }

    private static void BotTest()
    {
        Verdict verdict = BotProfile(1).Evaluate();
        PrintVector("bot", verdict);
        CheckEqual("bot.state", verdict.State, "ai");
        CheckClose("bot.score", verdict.Score, 0.5820143052143052);
        CheckClose("bot.confidence", verdict.Confidence, 1.0);
        CheckClose("bot.spanMs", verdict.SpanMs, 6900.0);
        CheckEqual("bot.signature", verdict.Signature, "os-computer-use");
        CheckClose("bot.signatureRisk", verdict.SignatureRisk, 0.5546975546975547);
        CheckEqual("bot.signatures.count", verdict.Signatures.Count, 1);
        CheckEqual("bot.signatures[0].id", verdict.Signatures[0].Id, "os-computer-use");
        CheckClose("bot.signatures[0].risk", verdict.Signatures[0].Risk, 0.5546975546975547);
        CheckClose("bot.signatures[0].confidence", verdict.Signatures[0].Confidence, 1.0);
        CheckEqual("bot.rejected", verdict.Rejected, 0);
    }

    private static void SkydiveTest()
    {
        Verdict verdict = SkydiveProfile(1, true).Evaluate();
        PrintVector("skydive", verdict);
        CheckEqual("skydive.state", verdict.State, "ai");
        CheckClose("skydive.score", verdict.Score, 0.8787878787878789);
        CheckClose("skydive.confidence", verdict.Confidence, 0.7766666666666667);
        CheckClose("skydive.spanMs", verdict.SpanMs, 2630.0);
        CheckEqual("skydive.signature", verdict.Signature, "openai-skydive");
        CheckClose("skydive.signatureRisk", verdict.SignatureRisk, 1.0);
        CheckEqual("skydive.signatures.count", verdict.Signatures.Count, 2);
        CheckEqual("skydive.order[0]", verdict.Signatures[0].Id, "openai-skydive");
        CheckClose("skydive.risk[0]", verdict.Signatures[0].Risk, 1.0);
        CheckClose("skydive.confidence[0]", verdict.Signatures[0].Confidence, 0.7);
        CheckEqual("skydive.order[1]", verdict.Signatures[1].Id, "os-computer-use");
        CheckClose("skydive.risk[1]", verdict.Signatures[1].Risk, 1.0);
        CheckClose("skydive.confidence[1]", verdict.Signatures[1].Confidence, 0.7);
        CheckEqual("skydive.rejected", verdict.Rejected, 0);
    }

    private static Detector FastHumanKeysProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        double t = 1000.0;
        for (int index = 0; index < 80; index++)
        {
            double gap = 12.0 + ((index * 29 + 7) % 39);
            double hold = 35.0 + ((index * 13 + 3) % 31);
            detector.FeedKey(t, 0, 0, 1);
            if (index % 2 == 0)
            {
                detector.FeedInput(t + 8.0, 0, 1);
            }
            detector.FeedKey(t + hold, 1, 0, 1);
            t += gap + hold;
        }
        return detector;
    }

    private static Detector ProGamerButtonsProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        double t = 1000.0;
        for (int index = 0; index < 30; index++)
        {
            double gap = 110.0 + ((index * 37 + 5) % 81);
            double hold = 45.0 + ((index * 17 + 9) % 46);
            detector.FeedButton(t, 0, 0, 1);
            detector.FeedButton(t + hold, 1, 0, 1);
            t += gap + hold;
        }
        for (int index = 0; index < 160; index++)
        {
            double wobble = ((index * 11) % 13) * 0.09 + ((index * 5) % 7) * 0.13;
            detector.FeedAxis(1000.0 + index * 24.0, 0, wobble, 1);
        }
        return detector;
    }

    private static Detector SlowSwitchHumanProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        double t = 1000.0;
        for (int index = 0; index < 16; index++)
        {
            detector.FeedDiscrete(t, index % 3, 1);
            detector.FeedButton(t + 120.0, 0, 0, 1);
            detector.FeedButton(t + 120.0 + 150.0 + ((index * 31) % 200), 1, 0, 1);
            t += 650.0 + ((index * 53 + 17) % 300);
        }
        for (int index = 0; index < 64; index++)
        {
            double drift = ((index * 3) % 11) * 0.07 + ((index * 7) % 5) * 0.19;
            detector.FeedAxis(1000.0 + index * 200.0, 0, drift, 1);
        }
        return detector;
    }

    private static Detector PollBotExtremeProfile()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 300; index++)
        {
            detector.FeedAxis(1000.0 + index * 1.0, 0, index * 0.001, 1);
        }
        for (int index = 0; index < 40; index++)
        {
            double downT = 2000.0 + index * 8.0;
            detector.FeedButton(downT, 0, 0, 1);
            detector.FeedButton(downT + 1.0, 1, 0, 1);
        }
        for (int index = 0; index < 40; index++)
        {
            detector.FeedDiscrete(3000.0 + index * 16.0, index % 4, 1);
        }
        return detector;
    }
    private static void TouchHumanTest()
    {
        Verdict verdict = TouchHumanProfile().Evaluate();
        PrintVector("touchHuman", verdict);
        CheckEqual("touchHuman.state", verdict.State, "human");
        CheckClose("touchHuman.score", verdict.Score, 0.05024937404049376);
        CheckClose("touchHuman.confidence", verdict.Confidence, 1.0);
        CheckEqual("touchHuman.signatures", verdict.Signatures.Count, 0);
    }

    private static void TouchBotTest()
    {
        Verdict verdict = TouchBotProfile().Evaluate();
        PrintVector("touchBot", verdict);
        CheckEqual("touchBot.state", verdict.State, "ai");
        CheckClose("touchBot.score", verdict.Score, 0.8615888615888615);
        CheckEqual("touchBot.signature", verdict.Signature, "openai-skydive");
        CheckClose("touchBot.signatureRisk", verdict.SignatureRisk, 0.9810810810810812);
    }

    private static void CliAgentTest()
    {
        Verdict verdict = CliAgentProfile().Evaluate();
        PrintVector("cliAgent", verdict);
        CheckEqual("cliAgent.state", verdict.State, "ai");
        CheckClose("cliAgent.score", verdict.Score, 0.5357142857142857);
        CheckClose("cliAgent.confidence", verdict.Confidence, 0.6666666666666666);
        CheckEqual("cliAgent.signature", verdict.Signature, "llm-text-agent");
        CheckClose("cliAgent.signatureRisk", verdict.SignatureRisk, 0.75);
    }

    private static void GamepadBotTest()
    {
        Verdict verdict = GamepadBotProfile().Evaluate();
        PrintVector("gamepadBot", verdict);
        CheckEqual("gamepadBot.state", verdict.State, "ai");
        CheckClose("gamepadBot.score", verdict.Score, 0.7142857142857143);
        CheckClose("gamepadBot.confidence", verdict.Confidence, 0.8333333333333334);
        CheckEqual("gamepadBot.signature", verdict.Signature, "headless-input-agent");
        CheckClose("gamepadBot.signatureRisk", verdict.SignatureRisk, 1.0);
    }

    private static void SensorHumanTest()
    {
        Verdict verdict = SensorHumanProfile().Evaluate();
        PrintVector("sensorHuman", verdict);
        CheckEqual("sensorHuman.state", verdict.State, "human");
        CheckClose("sensorHuman.score", verdict.Score, 0.04677347183584429);
        CheckClose("sensorHuman.confidence", verdict.Confidence, 0.9);
        CheckEqual("sensorHuman.signatures", verdict.Signatures.Count, 0);
    }

    private static void V11ChannelsTest()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        detector.FeedButton(10.0, 0, 0, 1);
        detector.FeedButton(20.0, 0, 256, 1);
        detector.FeedAxis(30.0, 9, 0.5, 1);
        detector.FeedAxis(40.0, 0, double.NaN, 1);
        detector.FeedDiscrete(50.0, 16, 1);
        detector.FeedDiscrete(60.0, 3, 1);
        CheckEqual("v11.rejected", detector.RejectedCount, 4);
        for (int index = 0; index < 3000; index++)
        {
            detector.FeedDiscrete(100.0 + index * 80.0, 0, 1);
        }
        CheckEqual("v11.discreteBounded", detector.DiscreteBufferCount, 2048);
    }
    private static void HostileTest()
    {
        Detector detector = HostileProfile();
        Verdict verdict = detector.Evaluate();
        PrintVector("hostile", verdict);
        Check("hostile.integrityFailed", detector.IntegrityFailed);
        CheckEqual("hostile.state", verdict.State, "measuring");
        CheckClose("hostile.score", verdict.Score, 0.0);
        CheckClose("hostile.confidence", verdict.Confidence, 0.0);
        CheckClose("hostile.spanMs", verdict.SpanMs, 0.0);
        CheckEqual("hostile.signatures", verdict.Signatures.Count, 0);
        CheckEqual("hostile.signature", verdict.Signature, null);
        CheckEqual("hostile.rejected", verdict.Rejected, 11);
    }

    private static void InsufficientTest()
    {
        Verdict verdict = new Detector(new Config { Confirmations = 1 }).Evaluate();
        PrintVector("insufficient", verdict);
        CheckEqual("insufficient.state", verdict.State, "measuring");
        CheckClose("insufficient.score", verdict.Score, 0.0);
        CheckClose("insufficient.confidence", verdict.Confidence, 0.0);
        CheckClose("insufficient.spanMs", verdict.SpanMs, 0.0);
        CheckEqual("insufficient.signatures", verdict.Signatures.Count, 0);
        CheckEqual("insufficient.rejected", verdict.Rejected, 0);
    }

    private static void ConfirmationsTest()
    {
        Detector detector = BotProfile(3);
        CheckEqual("1a evaluacion", detector.Evaluate().State, "measuring");
        CheckEqual("2a evaluacion", detector.Evaluate().State, "measuring");
        CheckEqual("3a evaluacion", detector.Evaluate().State, "ai");
    }

    private static void ClockRollbackTest()
    {
        Detector detector = HumanProfile();
        CheckEqual("evaluacion inicial", detector.Evaluate().State, "human");
        Verdict locked = detector.Evaluate(0.0);
        CheckEqual("reloj atrasado => measuring", locked.State, "measuring");
        CheckClose("reloj atrasado score", locked.Score, 0.0);
        CheckClose("reloj atrasado confidence", locked.Confidence, 0.0);
        Check("integridad marcada", detector.IntegrityFailed);
        CheckEqual("sticky", detector.Evaluate(20000.0).State, "measuring");
        detector.Reset();
        CheckEqual("tras reset", detector.Evaluate().State, "measuring");
        Check("reset limpia integridad", !detector.IntegrityFailed);
    }

    private static void BoundedBuffersTest()
    {
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 6000; index++)
        {
            detector.FeedPointer(0.0, 0.0, (double)index, 0, 0, 1);
        }
        CheckEqual("pointer cap", detector.PointBufferCount, 4096);
        CheckClose("descarta el mas antiguo", detector.GetRecentPoints()[0].T, 1904.0);
        CheckEqual("sin rechazos", detector.Evaluate().Rejected, 0);

        Detector events = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 3000; index++)
        {
            events.FeedClick(0.0, 0.0, (double)index, 0, 0, 1);
            events.FeedKey((double)index, 0, 0, 1);
            events.FeedScroll(0.0, 0.0, (double)index, 1, 0);
            events.FeedInput((double)index, 0, 1);
        }
        CheckEqual("click cap", events.ClickBufferCount, 2048);
        CheckEqual("key cap", events.KeyBufferCount, 2048);
        CheckEqual("scroll cap", events.ScrollBufferCount, 2048);
        CheckEqual("input cap", events.InputBufferCount, 2048);
        CheckEqual("eventos sin rechazos", events.RejectedCount, 0);
    }

    private static void ConfigClampTest()
    {
        Detector low = new Detector(new Config { MaxAgeMs = -100, Confirmations = 999 });
        CheckEqual("maxAge -100", low.MaxAgeMs, 1000);
        CheckEqual("confirmations 999", low.Confirmations, 10);

        Detector nonFinite = new Detector(new Config
        {
            MaxAgeMs = double.NaN,
            Confirmations = double.PositiveInfinity
        });
        CheckEqual("maxAge NaN", nonFinite.MaxAgeMs, 15000);
        CheckEqual("confirmations Infinity", nonFinite.Confirmations, 3);

        Detector high = new Detector(new Config { MaxAgeMs = 999999, Confirmations = 0 });
        CheckEqual("maxAge alto", high.MaxAgeMs, 120000);
        CheckEqual("confirmations 0", high.Confirmations, 1);

        Detector defaults = new Detector();
        CheckEqual("maxAge default", defaults.MaxAgeMs, 15000);
        CheckEqual("confirmations default", defaults.Confirmations, 3);
        CheckEqual("decisive default", defaults.DecisiveSignatures, false);

        Detector fractional = new Detector(new Config { MaxAgeMs = 1500.9, Confirmations = 3.9 });
        CheckEqual("maxAge truncado", fractional.MaxAgeMs, 1500);
        CheckEqual("confirmations truncado", fractional.Confirmations, 3);
    }

    private static void IngestionTest()
    {
        Detector detector = new Detector();
        detector.FeedPointer(double.NaN, 0.0, 10.0, 0, 0, 1);
        detector.FeedPointer(0.0, double.PositiveInfinity, 10.0, 0, 0, 1);
        detector.FeedPointer(0.0, 0.0, -5.0, 0, 0, 1);
        detector.FeedPointer(0.0, 0.0, 10.0, 3, 0, 1);
        detector.FeedPointer(0.0, 0.0, 10.0, 0, 4, 1);
        detector.FeedClick(double.NaN, 0.0, 10.0, 0, 0, 1);
        detector.FeedClick(0.0, 0.0, double.NegativeInfinity, 0, 0, 1);
        detector.FeedClick(0.0, 0.0, 10.0, 2, 0, 1);
        detector.FeedKey(double.NaN, 0, 0, 1);
        detector.FeedKey(10.0, 2, 0, 1);
        detector.FeedKey(10.0, 0, 8, 1);
        detector.FeedScroll(0.0, double.NaN, 10.0, 1, 0);
        detector.FeedScroll(0.0, 0.0, 10.0, 1, 2);
        detector.FeedInput(-1.0, 0, 1);
        detector.FeedInput(10.0, 6, 1);

        CheckEqual("15 entradas invalidas rechazadas", detector.RejectedCount, 15);
        CheckEqual("ninguna aceptada", detector.AcceptedCount, 0);
        CheckEqual("buffer de puntero vacio", detector.PointBufferCount, 0);

        Detector extremes = new Detector();
        extremes.FeedPointer(1.0, 2.0, 0.0, 2, 3, 0);
        extremes.FeedClick(1.0, 2.0, 0.0, 1, 9, 0);
        extremes.FeedKey(0.0, 1, 7, 0);
        extremes.FeedScroll(1.0, 2.0, 0.0, 0, 1);
        extremes.FeedInput(0.0, 5, 0);
        CheckEqual("enums limite aceptados", extremes.AcceptedCount, 5);
        CheckEqual("sin rechazos en limites", extremes.RejectedCount, 0);
        CheckEqual("puntero almacenado", extremes.PointBufferCount, 1);
        CheckEqual("clic almacenado", extremes.ClickBufferCount, 1);
        CheckEqual("tecla almacenada", extremes.KeyBufferCount, 1);
        CheckEqual("scroll almacenado", extremes.ScrollBufferCount, 1);
        CheckEqual("input almacenado", extremes.InputBufferCount, 1);
    }

    private static void TrustedNormalizationTest()
    {
        Detector detector = new Detector();
        detector.FeedPointer(1.0, 2.0, 10.0, 0, 0, 7);
        detector.FeedPointer(1.0, 2.0, 20.0, 0, 0, 0);
        detector.FeedKey(10.0, 0, 0, 99);
        detector.FeedClick(1.0, 2.0, 10.0, 0, 0, -5);
        detector.FeedScroll(0.0, 1.0, 10.0, 2, 0);
        detector.FeedInput(10.0, 0, 5);

        CheckEqual("puntero trusted 7 => 1", detector.GetRecentPoints()[0].Trusted, 1);
        CheckEqual("puntero trusted 0 => 0", detector.GetRecentPoints()[1].Trusted, 0);
        CheckEqual("tecla trusted 99 => 1", detector.GetRecentKeys()[0].Trusted, 1);
        CheckEqual("clic trusted -5 => 1", detector.GetRecentClicks()[0].Trusted, 1);
        CheckEqual("scroll trusted 2 => 1", detector.GetRecentScrolls()[0].Trusted, 1);
        CheckEqual("input trusted 5 => 1", detector.GetRecentInputs()[0].Trusted, 1);
    }

    private static void BufferRollbackTest()
    {
        Detector detector = new Detector();
        detector.FeedKey(1000.0, 0, 0, 1);
        detector.FeedKey(2000.0, 1, 0, 1);
        detector.FeedPointer(0.0, 0.0, 500.0, 0, 0, 1);
        CheckEqual("cada buffer valida su propio tiempo", detector.PointBufferCount, 1);
        CheckEqual("teclas aceptadas", detector.KeyBufferCount, 2);

        detector.FeedKey(1000.0, 0, 0, 1);
        detector.FeedKey(1000.0, 0, 0, 1);
        Check("dos rollbacks aun no bloquean", !detector.IntegrityFailed);
        CheckEqual("dos rechazos", detector.RejectedCount, 2);

        detector.FeedKey(1000.0, 0, 0, 1);
        Check("tres rollbacks bloquean", detector.IntegrityFailed);
        CheckEqual("contador de rollbacks", detector.RollbackCount, 3);

        Verdict locked = detector.Evaluate();
        CheckEqual("estado bloqueado", locked.State, "measuring");
        CheckClose("score bloqueado", locked.Score, 0.0);
        CheckClose("confidence bloqueada", locked.Confidence, 0.0);
        CheckEqual("sin firmas bloqueado", locked.Signatures.Count, 0);

        detector.Reset();
        Check("reset limpia integridad", !detector.IntegrityFailed);
        CheckEqual("reset limpia rechazos", detector.RejectedCount, 0);
        CheckEqual("reset limpia rollbacks", detector.RollbackCount, 0);
    }

    private static void RejectedRatioTest()
    {
        Detector detector = new Detector();
        detector.FeedKey(10.0, 0, 0, 1);
        detector.FeedKey(double.NaN, 0, 0, 1);
        detector.FeedKey(double.NaN, 0, 0, 1);
        detector.FeedKey(double.NaN, 0, 0, 1);
        Check("aun no marcado antes de evaluar", !detector.IntegrityFailed);

        Verdict verdict = detector.Evaluate();
        Check("rechazos mayoritarios bloquean", detector.IntegrityFailed);
        CheckEqual("estado measuring", verdict.State, "measuring");
        CheckEqual("rejected", verdict.Rejected, 3);
        CheckClose("score cero", verdict.Score, 0.0);

        Detector healthy = new Detector();
        for (int index = 0; index < 10; index++)
        {
            healthy.FeedKey(index * 10.0, 0, 0, 1);
        }
        healthy.FeedKey(double.NaN, 0, 0, 1);
        healthy.FeedKey(double.NaN, 0, 0, 1);
        Verdict healthyVerdict = healthy.Evaluate();
        Check("evidencia suficiente no bloquea", !healthy.IntegrityFailed);
        CheckEqual("dos rechazos registrados", healthyVerdict.Rejected, 2);
    }

    private static void FailClosedTest()
    {
        // Teclado perfecto (score 1) pero solo 9 pulsaciones: confidence = 0.15.
        Detector detector = new Detector(new Config { Confirmations = 1 });
        for (int index = 0; index < 9; index++)
        {
            detector.FeedKey(index * 50.0, 0, 0, 0);
            detector.FeedKey(index * 50.0 + 1.0, 1, 0, 0);
        }
        Verdict verdict = detector.Evaluate();
        Console.WriteLine("  score alto / evidencia baja: score=" + Format(verdict.Score)
            + " confidence=" + Format(verdict.Confidence));
        Check("score alto", verdict.Score >= 0.99);
        Check("confidence por debajo del minimo", verdict.Confidence < 0.35);
        CheckEqual("fail closed => measuring", verdict.State, "measuring");
        Check("nunca human con evidencia insuficiente", verdict.State != "human");
    }

    private static void DecisiveOptInTest()
    {
        Detector gated = SkydiveProfile(3, false);
        CheckEqual("sin opt-in 1a", gated.Evaluate().State, "measuring");
        CheckEqual("sin opt-in 2a", gated.Evaluate().State, "measuring");
        CheckEqual("sin opt-in 3a", gated.Evaluate().State, "ai");

        Detector decisive = SkydiveProfile(3, true);
        Verdict first = decisive.Evaluate();
        CheckEqual("opt-in decide en 1a", first.State, "ai");
        CheckEqual("firma decisiva", first.Signature, "openai-skydive");
        CheckClose("riesgo decisivo", first.SignatureRisk, 1.0);
    }

    private static void IndependentInstancesTest()
    {
        Detector human = HumanProfile();
        Detector bot = BotProfile(1);
        Verdict humanVerdict = human.Evaluate();
        Verdict botVerdict = bot.Evaluate();
        CheckEqual("human independiente", humanVerdict.State, "human");
        CheckEqual("bot independiente", botVerdict.State, "ai");
        CheckClose("human score intacto", humanVerdict.Score, 0.05024937404049376);
        CheckClose("bot score intacto", botVerdict.Score, 0.5820143052143052);

        Detector first = HumanProfile();
        Detector second = HumanProfile();
        Verdict a = first.Evaluate();
        Verdict b = second.Evaluate();
        Check("dos instancias identicas", a.State == b.State && a.Score == b.Score && a.Confidence == b.Confidence);

        Detector left = new Detector(new Config { Confirmations = 1 });
        Detector right = new Detector(new Config { Confirmations = 1 });
        left.FeedKey(1000.0, 0, 0, 1);
        right.FeedKey(2000.0, 0, 0, 1);
        left.FeedKey(1100.0, 1, 0, 1);
        right.FeedKey(2100.0, 1, 0, 1);
        CheckEqual("instancia A", left.KeyBufferCount, 2);
        CheckEqual("instancia B", right.KeyBufferCount, 2);
        CheckEqual("instancia A sin rechazos", left.RejectedCount, 0);
        CheckEqual("instancia B sin rechazos", right.RejectedCount, 0);
    }

    private static void NumericApiTest()
    {
        MethodInfo[] methods = typeof(Detector).GetMethods(
            BindingFlags.Public | BindingFlags.Instance | BindingFlags.DeclaredOnly);
        bool hasTextParameter = false;
        for (int methodIndex = 0; methodIndex < methods.Length; methodIndex++)
        {
            ParameterInfo[] parameters = methods[methodIndex].GetParameters();
            for (int parameterIndex = 0; parameterIndex < parameters.Length; parameterIndex++)
            {
                if (parameters[parameterIndex].ParameterType == typeof(string))
                {
                    hasTextParameter = true;
                }
            }
        }
        Check("ningun parametro string en Detector", !hasTextParameter);

        ConstructorInfo[] constructors = typeof(Detector).GetConstructors();
        bool constructorText = false;
        for (int index = 0; index < constructors.Length; index++)
        {
            ParameterInfo[] parameters = constructors[index].GetParameters();
            for (int parameterIndex = 0; parameterIndex < parameters.Length; parameterIndex++)
            {
                if (parameters[parameterIndex].ParameterType == typeof(string))
                {
                    constructorText = true;
                }
            }
        }
        Check("ningun constructor recibe texto", !constructorText);
        CheckEqual("namespace publico", typeof(Detector).Namespace, "IsThatAnAi");
        CheckEqual("ensamblado", typeof(Detector).Assembly.GetName().Name, "IsThatAnAi");
    }

    private static void DeterminismTest()
    {
        Detector detector = HumanProfile();
        Verdict first = detector.Evaluate();
        Verdict second = detector.Evaluate();
        CheckClose("score reproducible", first.Score, second.Score);
        CheckClose("confidence reproducible", first.Confidence, second.Confidence);
        CheckClose("span reproducible", first.SpanMs, second.SpanMs);
        CheckEqual("estado reproducible", first.State, second.State);
        CheckEqual("firmas reproducibles", first.Signatures.Count, second.Signatures.Count);
    }
}
