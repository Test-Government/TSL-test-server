package ee.test_gov.tsl.server.metrics;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.boot.context.properties.bind.Bindable;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.io.ByteArrayResource;
import org.springframework.mock.env.MockEnvironment;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;

class MetricsExposureEnvironmentPostProcessorTest {

    private static final String INCLUDE = MetricsExposureEnvironmentPostProcessor.INCLUDE;

    private final MetricsExposureEnvironmentPostProcessor processor = new MetricsExposureEnvironmentPostProcessor();

    @ParameterizedTest
    @CsvSource(delimiter = '|', value = {
            "health,info          | health,info,prometheus",
            "info, metrics        | info,metrics,health,prometheus",
            "prometheus           | prometheus,health",
            "''                   | health,prometheus",
    })
    void addsWhatIsMissingAndKeepsTheRest(String configured, String expected) {
        final MockEnvironment environment = new MockEnvironment().withProperty(INCLUDE, configured);

        processor.postProcessEnvironment(environment, null);

        assertEquals(expected, environment.getProperty(INCLUDE));
    }

    @ParameterizedTest
    @CsvSource(delimiter = '|', value = {"*", "health,info,prometheus", "prometheus, health"})
    void leavesAListThatHasBothAlone(String configured) {
        final MockEnvironment environment = new MockEnvironment().withProperty(INCLUDE, configured);

        processor.postProcessEnvironment(environment, null);

        assertEquals(configured, environment.getProperty(INCLUDE));
        assertFalse(environment.getPropertySources().contains(MetricsExposureEnvironmentPostProcessor.PROPERTY_SOURCE));
    }

    @Test
    void readsAListWrittenAsAYamlSequence() throws IOException {
        final MockEnvironment environment = new MockEnvironment();
        addYaml(environment, "consumer", "management.endpoints.web.exposure.include: [health, info]");

        processor.postProcessEnvironment(environment, null);

        assertEquals(List.of("health", "info", "prometheus"), exposed(environment));
    }

    @Test
    void readsTheListThatWinsNotAScalarBelowIt() throws IOException {
        // The server's own file names all three as one value; the configuration above it has a sequence
        // without prometheus, and that sequence is what the endpoints would bind.
        final MockEnvironment environment = new MockEnvironment();
        addYaml(environment, "own", "management.endpoints.web.exposure.include: health,info,prometheus");
        addYaml(environment, "consumer", "management:\n  endpoints:\n    web:\n      exposure:\n        include:\n          - info\n");

        processor.postProcessEnvironment(environment, null);

        assertEquals(List.of("info", "health", "prometheus"), exposed(environment));
    }

    /** What the endpoints bind: the list of the first property source that has one, in either form. */
    private static List<String> exposed(ConfigurableEnvironment environment) {
        return Binder.get(environment).bind(INCLUDE, Bindable.listOf(String.class)).get();
    }

    /** A YAML document as a property source, above those already there. */
    private static void addYaml(ConfigurableEnvironment environment, String name, String yaml) throws IOException {
        new YamlPropertySourceLoader()
                .load(name, new ByteArrayResource(yaml.getBytes(StandardCharsets.UTF_8)))
                .forEach(environment.getPropertySources()::addFirst);
    }

    @Test
    void readsResidentMemoryInBytes() {
        assertEquals(204800.0, ProcessMetrics.residentBytes(List.of("VmPeak:\t  999 kB", "VmRSS:\t     200 kB")));
        assertEquals(Double.NaN, ProcessMetrics.residentBytes(List.of("Name:\tjava")));
    }

}
