using System;
using System.Globalization;
using IsThatAnAi;

/// <summary>
/// Consumidor externo minimo: compila contra IsThatAnAi.dll y valida el
/// perfil skydive sin recompilar el detector. Simula una app cualquiera.
/// </summary>
internal static class ConsumerProgram
{
    private static int Main()
    {
        Detector detector = new Detector(new Config
        {
            Confirmations = 1,
            DecisiveSignatures = true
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

        Verdict verdict = detector.Evaluate();
        bool ok = verdict.State == "ai"
            && verdict.Signature == "openai-skydive"
            && Math.Abs(verdict.SignatureRisk - 1.0) <= 1e-9
            && Math.Abs(verdict.Score - 0.8787878787878789) <= 1e-9
            && Math.Abs(verdict.Confidence - 0.7766666666666667) <= 1e-9
            && verdict.Signatures.Count == 2
            && verdict.Signatures[0].Id == "openai-skydive"
            && verdict.Signatures[1].Id == "os-computer-use";

        Console.WriteLine("Consumidor externo C# - solo referencia IsThatAnAi.dll");
        Console.WriteLine("state=" + verdict.State
            + " score=" + verdict.Score.ToString("R", CultureInfo.InvariantCulture)
            + " confidence=" + verdict.Confidence.ToString("R", CultureInfo.InvariantCulture)
            + " signature=" + (verdict.Signature == null ? "<none>" : verdict.Signature)
            + " risk=" + verdict.SignatureRisk.ToString("R", CultureInfo.InvariantCulture));
        Console.WriteLine("firmas=" + verdict.Signatures.Count
            + " primera=" + verdict.Signatures[0].Id
            + " segunda=" + verdict.Signatures[1].Id);

        if (ok)
        {
            Console.WriteLine("RESULTADO CONSUMIDOR: PASS");
            return 0;
        }
        Console.WriteLine("RESULTADO CONSUMIDOR: FAIL");
        return 1;
    }
}
