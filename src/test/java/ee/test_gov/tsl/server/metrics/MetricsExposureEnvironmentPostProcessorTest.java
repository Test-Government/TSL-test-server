package ee.test_gov.tsl.server.metrics;

import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.CsvSource;
import org.springframework.mock.env.MockEnvironment;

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
    void readsResidentMemoryInBytes() {
        assertEquals(204800.0, ProcessMetrics.residentBytes(List.of("VmPeak:\t  999 kB", "VmRSS:\t     200 kB")));
        assertEquals(Double.NaN, ProcessMetrics.residentBytes(List.of("Name:\tjava")));
    }

}
