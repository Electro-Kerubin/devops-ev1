package org.sanosysalvos.security;

import jakarta.servlet.DispatcherType;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;
import org.sanosysalvos.controller.RegionController;
import org.sanosysalvos.service.RegionService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Política de acceso a Actuator. En esta capa web los endpoints de Actuator no se cargan, por lo que
 * 404 significa "la seguridad dejó pasar la petición" y 403 "la seguridad la bloqueó".
 */
@WebMvcTest(controllers = RegionController.class, properties = "jwt.secret=" + JwtTestSupport.SECRET)
@Import({SecurityConfig.class, JwtFilter.class})
class ActuatorSecurityTest {

    @Autowired private MockMvc mockMvc;
    @MockitoBean private RegionService regionService;

    @ParameterizedTest
    @ValueSource(strings = {"/actuator/health", "/actuator/health/liveness", "/actuator/health/readiness",
            "/actuator/prometheus"})
    void sondasYMetricas_sinToken_noSeBloquean(String ruta) throws Exception {
        mockMvc.perform(get(ruta)).andExpect(status().isNotFound());
    }

    @Test
    void reenvioInternoDeError_noSeConvierteEn403() throws Exception {
        mockMvc.perform(get("/error").with(request -> {
                    request.setDispatcherType(DispatcherType.ERROR);
                    return request;
                }))
                .andExpect(result -> assertNotEquals(403, result.getResponse().getStatus()));
    }

    @ParameterizedTest
    @ValueSource(strings = {"/actuator/env", "/actuator/heapdump", "/actuator"})
    void restoDeActuator_sinToken_debeResponder403(String ruta) throws Exception {
        mockMvc.perform(get(ruta)).andExpect(status().isForbidden());
    }
}
