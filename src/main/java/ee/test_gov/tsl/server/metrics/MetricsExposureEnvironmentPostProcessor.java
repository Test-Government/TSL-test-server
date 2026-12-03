package ee.test_gov.tsl.server.metrics;

import org.springframework.boot.EnvironmentPostProcessor;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.context.properties.bind.Bindable;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.core.Ordered;
import org.springframework.core.env.ConfigurableEnvironment;
import org.springframework.core.env.MapPropertySource;

import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Keeps the {@code health} and {@code prometheus} endpoints exposed whatever the configuration lists in
 * {@code management.endpoints.web.exposure.include}: the list is the configuration's own, and a file written
 * before the server had metrics names neither. The two are added to the list; nothing is taken from it.
 * <p>
 * An endpoint is switched off with {@code management.endpoint.<name>.access=none}, or kept out of the list
 * with {@code management.endpoints.web.exposure.exclude}: neither is touched here.
 */
public class MetricsExposureEnvironmentPostProcessor implements EnvironmentPostProcessor, Ordered {

    static final String INCLUDE = "management.endpoints.web.exposure.include";
    static final String PROPERTY_SOURCE = "tslAlwaysExposedEndpoints";
    private static final Set<String> ALWAYS = Set.of("health", "prometheus");

    @Override
    public void postProcessEnvironment(ConfigurableEnvironment environment, SpringApplication application) {
        // Bound as the endpoints bind it, so that a list written as a YAML sequence or as indexed keys
        // (include[0], …_INCLUDE_0_) is read like one written as a comma-separated value.
        final List<String> configured = Binder.get(environment)
                .bind(INCLUDE, Bindable.listOf(String.class))
                .orElse(List.of());
        final Set<String> include = new LinkedHashSet<>();
        configured.stream()
                .map(String::trim)
                .filter(name -> !name.isEmpty())
                .forEach(include::add);
        if (include.contains("*") || include.containsAll(ALWAYS)) {
            return;
        }
        ALWAYS.stream().sorted().forEach(include::add);
        environment.getPropertySources().addFirst(
                new MapPropertySource(PROPERTY_SOURCE, Map.of(INCLUDE, String.join(",", include))));
    }

    /**
     * After the configuration files have been read.
     */
    @Override
    public int getOrder() {
        return Ordered.LOWEST_PRECEDENCE;
    }

}
