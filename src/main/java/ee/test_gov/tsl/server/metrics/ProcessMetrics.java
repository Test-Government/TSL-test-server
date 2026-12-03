package ee.test_gov.tsl.server.metrics;

import io.micrometer.core.instrument.FunctionCounter;
import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.core.instrument.binder.MeterBinder;
import lombok.NonNull;
import org.springframework.stereotype.Component;

import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;

/**
 * The two process metrics every Prometheus client library has and Micrometer does not:
 * {@code process_cpu_seconds_total} and {@code process_resident_memory_bytes}, under the names the other
 * Test-Government mocks use, so that one dashboard reads all of them.
 */
@Component
public class ProcessMetrics implements MeterBinder {

    private static final Path STATUS = Path.of("/proc/self/status");

    @Override
    public void bindTo(@NonNull MeterRegistry registry) {
        if (ManagementFactory.getOperatingSystemMXBean() instanceof com.sun.management.OperatingSystemMXBean os) {
            FunctionCounter.builder("process.cpu.seconds", os, bean -> bean.getProcessCpuTime() / 1e9)
                    .description("Total user and system CPU time spent in seconds")
                    .register(registry);
        }
        if (Files.isReadable(STATUS)) {
            Gauge.builder("process.resident.memory.bytes", ProcessMetrics::residentBytes)
                    .description("Resident memory size in bytes")
                    .register(registry);
        }
    }

    /**
     * VmRSS of /proc/self/status, which the kernel gives in kB; NaN where there is none.
     */
    static double residentBytes() {
        try {
            return residentBytes(Files.readAllLines(STATUS));
        } catch (IOException | RuntimeException e) {
            return Double.NaN;
        }
    }

    static double residentBytes(List<String> status) {
        return status.stream()
                .filter(line -> line.startsWith("VmRSS:"))
                .map(line -> line.replaceAll("[^0-9]", ""))
                .filter(digits -> !digits.isEmpty())
                .mapToDouble(digits -> Long.parseLong(digits) * 1024.0)
                .findFirst()
                .orElse(Double.NaN);
    }

}
