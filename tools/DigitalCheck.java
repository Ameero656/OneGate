import de.neemann.digital.cli.CircuitLoader;
import de.neemann.digital.core.ErrorDetector;
import de.neemann.digital.core.Model;
import de.neemann.digital.core.ObservableValue;
import de.neemann.digital.core.memory.CounterPreset;
import de.neemann.digital.core.memory.Register;
import de.neemann.digital.core.memory.RegisterFile;
import java.io.File;
import java.io.PrintWriter;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.List;

/** Executes the actual Digital model; expected vectors come from onegate_model.py. */
public class DigitalCheck {
    public static void main(String[] args) throws Exception {
        Model model = new CircuitLoader(new File(args[0]), false).createModel();
        ErrorDetector errors = new ErrorDetector();
        model.addObserver(errors);
        try (PrintWriter csv = new PrintWriter(args[2], "UTF-8")) {
            if (model.findNode(RegisterFile.class).size() != 1 ||
                model.findNode(CounterPreset.class).size() != 1 || model.getClocks().size() != 1)
                throw new AssertionError("Unexpected Digital hierarchy");
            RegisterFile ram = model.findNode(RegisterFile.class).get(0);
            CounterPreset pc = model.findNode(CounterPreset.class).get(0);
            Register link = null;
            for (Register reg : model.findNode(Register.class))
                if ("LINK".equals(reg.getLabel())) link = reg;
            if (link == null) throw new AssertionError("LINK missing");
            ObservableValue clock = model.getClocks().get(0).getClockOutput();
            model.init();
            errors.check();
            csv.println("cycle,pc,link,ram");
            int cycle = 0;
            List<String> vectors = Files.readAllLines(Paths.get(args[1]), StandardCharsets.US_ASCII);
            for (String vector : vectors) {
                String[] fields = vector.trim().split("\\s+");
                if (fields.length != 10) throw new AssertionError("Malformed expected vectors");
                int before = Integer.parseInt(fields[1], 16);
                if (pc.getProgramCounter() != before)
                    throw new AssertionError("PC before cycle " + cycle + ": " + pc.getProgramCounter() + " expected " + before);
                clock.setBool(true); model.doStep(); errors.check();
                if (!model.isRunning()) throw new AssertionError("Digital stopped at cycle " + cycle);
                BigInteger bits = BigInteger.ZERO;
                for (int address = 0; address < 256; address++)
                    if (ram.getMemory().getDataWord(address) != 0) bits = bits.setBit(address);
                long expectedPC = Long.parseLong(fields[5], 16);
                long expectedLink = Long.parseLong(fields[6], 16);
                if (pc.getProgramCounter() != expectedPC || link.getValue() != expectedLink ||
                    !bits.equals(new BigInteger(fields[8], 16)))
                    throw new AssertionError("State mismatch cycle=" + cycle + " PC=" + pc.getProgramCounter() +
                        " expectedPC=" + expectedPC + " LINK=" + link.getValue() +
                        " RAM=" + bits.toString(16) + " expectedRAM=" + fields[8]);
                csv.printf("%d,%02x,%02x,%064x%n", cycle, pc.getProgramCounter(), link.getValue(), bits);
                clock.setBool(false); model.doStep(); errors.check();
                cycle++;
            }
            System.out.println("PASS Digital: " + cycle + " checked clock edges");
        } finally { model.close(); }
    }
}
