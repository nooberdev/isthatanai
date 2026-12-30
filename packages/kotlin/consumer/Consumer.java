import isthatanai.Config;
import isthatanai.Detector;
import isthatanai.Signature;
import isthatanai.Verdict;

import java.util.List;

/**
 * Consumidor externo mínimo del jar Kotlin.
 *
 * Usa SOLO la API pública desde Java (sin Gradle, sin Kotlin y sin frameworks)
 * y valida el perfil "skydive" publicado en spec/vectors.json. Demuestra que
 * el jar sirve para cualquier aplicación Java/Kotlin/Android.
 */
public final class Consumer {

    private static final double TOLERANCE = 1e-9;

    private Consumer() {
    }

    public static void main(String[] args) {
        Detector detector = new Detector(new Config(15000.0, 1.0, true));

        for (int index = 0; index < 14; index++) {
            double x = 120.0 + (index % 5) * 180.0;
            double y = 140.0 + (index % 4) * 160.0;
            double clickT = 200.0 + index * 200.0 + (index % 3) * 4.0;
            detector.feedPointer(x + 300.0, y, clickT - 24.0, 0, 0, 1);
            detector.feedPointer(x, y, clickT - 10.0, 0, 0, 1);
            detector.feedClick(x, y, clickT, 0, 0, 1);
            detector.feedClick(x, y, clickT + 2.0, 1, 0, 1);
        }

        Verdict verdict = detector.evaluate();

        require("ai".equals(verdict.getState()), "state: " + verdict.getState());
        require("openai-skydive".equals(verdict.getSignature()),
                "signature: " + verdict.getSignature());
        require(close(verdict.getScore(), 0.8787878787878789),
                "score: " + verdict.getScore());
        require(close(verdict.getConfidence(), 0.7766666666666667),
                "confidence: " + verdict.getConfidence());
        require(close(verdict.getSpanMs(), 2630.0), "spanMs: " + verdict.getSpanMs());
        require(close(verdict.getSignatureRisk(), 1.0),
                "signatureRisk: " + verdict.getSignatureRisk());
        require(verdict.getRejected() == 0, "rejected: " + verdict.getRejected());

        List<Signature> signatures = detector.getSignatures();
        require(signatures.size() == 2, "firmas: " + signatures.size());
        require("openai-skydive".equals(signatures.get(0).getId()),
                "firma 0: " + signatures.get(0).getId());
        require("os-computer-use".equals(signatures.get(1).getId()),
                "firma 1: " + signatures.get(1).getId());
        require(close(signatures.get(0).getRisk(), 1.0), "risk skydive");
        require(close(signatures.get(1).getRisk(), 1.0), "risk os");
        require(close(signatures.get(0).getConfidence(), 0.7), "confianza skydive");
        require(detector.getRejectedCount() == 0, "rejectedCount");
        require(Detector.STATE_AI.equals(verdict.getState()), "constante STATE_AI");

        // Sobrecarga evaluate(now) y metadatos públicos del jar.
        Verdict explicitNow = detector.evaluate(3000.0);
        require("ai".equals(explicitNow.getState()),
                "evaluate(now): " + explicitNow.getState());
        require(close(explicitNow.getScore(), 0.8787878787878789),
                "score con now: " + explicitNow.getScore());
        require(Detector.signatureIds().size() == 8, "catálogo de firmas");
        require("headless-input-agent".equals(Detector.signatureIds().get(5)),
                "headless-input-agent en el catálogo");
        require("challenge-evader".equals(Detector.signatureIds().get(6)),
                "challenge-evader penúltima del catálogo");
        require("replay-attack".equals(Detector.signatureIds().get(7)),
                "replay-attack debe ser la última del catálogo");
        require(Detector.SPEC.equals("is-that-an-ai native v1"), "SPEC");
        require(Detector.CAP_POINTER == 4096 && Detector.CAP_EVENT == 2048, "caps");
        require(new Config().getMaxAgeMs() == 15000.0, "Config() por defecto");
        require(new Detector(Config.DEFAULT).getConfirmations() == 3, "Config.DEFAULT");

        // v1.1 desde Java puro: mando sin interfaz (feedButton/feedAxis).
        Detector gamepad = new Detector(new Config(15000.0, 1.0, false));
        for (int index = 0; index < 30; index++) {
            double downT = 1000.0 + index * 150.0;
            gamepad.feedButton(downT, 0, 0, 1);
            gamepad.feedButton(downT + 3.0, 1, 0, 1);
        }
        for (int index = 0; index < 200; index++) {
            gamepad.feedAxis(1000.0 + index * 16.0, 0, index * 0.01, 1);
        }
        Verdict gamepadVerdict = gamepad.evaluate();
        require("ai".equals(gamepadVerdict.getState()), "gamepad state: " + gamepadVerdict.getState());
        require("headless-input-agent".equals(gamepadVerdict.getSignature()),
                "gamepad signature: " + gamepadVerdict.getSignature());
        require(close(gamepadVerdict.getScore(), 0.7142857142857143),
                "gamepad score: " + gamepadVerdict.getScore());
        require(close(gamepadVerdict.getSignatureRisk(), 1.0),
                "gamepad risk: " + gamepadVerdict.getSignatureRisk());

        // v1.2: MAX MODE sin reconocimiento ético se deniega y se audita.
        Detector ethics = new Detector();
        require(!ethics.setMaxMode(true, false), "setMaxMode sin ack debe denegarse");
        require(!ethics.getMaxMode(), "MAX MODE no debe activarse sin ack");
        require(ethics.debugReport().contains("max_mode_denied"), "denegación auditada");
        require(ethics.debugReport().contains("\"exactKeys\":[]"), "sin MAX no hay teclas exactas");

        System.out.println("Consumer Java: PASS");
        System.out.println("  state=" + verdict.getState());
        System.out.println("  score=" + verdict.getScore());
        System.out.println("  confidence=" + verdict.getConfidence());
        System.out.println("  spanMs=" + verdict.getSpanMs());
        System.out.println("  signature=" + verdict.getSignature());
        System.out.println("  signatures=" + signatures);
    }

    private static boolean close(double actual, double expected) {
        return Math.abs(actual - expected) <= TOLERANCE;
    }

    private static void require(boolean condition, String message) {
        if (!condition) {
            throw new AssertionError(message);
        }
    }
}
