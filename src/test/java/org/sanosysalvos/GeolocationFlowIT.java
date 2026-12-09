package org.sanosysalvos;

import org.junit.jupiter.api.MethodOrderer;
import org.junit.jupiter.api.Order;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestMethodOrder;
import org.sanosysalvos.security.JwtTestSupport;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.request.MockHttpServletRequestBuilder;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;
import org.testcontainers.postgresql.PostgreSQLContainer;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static org.hamcrest.Matchers.containsString;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

/**
 * Prueba de integración: aplicación completa (seguridad JWT, controladores, servicios, JPA y Flyway)
 * contra un PostgreSQL real. Se ejecuta en la fase verify (maven-failsafe-plugin) y requiere Docker.
 */
@Testcontainers
@SpringBootTest(properties = "jwt.secret=" + JwtTestSupport.SECRET)
@AutoConfigureMockMvc
@TestMethodOrder(MethodOrderer.OrderAnnotation.class)
class GeolocationFlowIT {

    @Container
    @ServiceConnection
    static final PostgreSQLContainer POSTGRES = new PostgreSQLContainer("postgres:16-alpine");

    private static final String AUTH = "Bearer " + JwtTestSupport.validToken();

    // Los identificadores creados se comparten entre pasos: el flujo es secuencial
    private static long idRegion;
    private static long idComuna;
    private static long idCoordenada;

    @Autowired
    private MockMvc mockMvc;

    private MockHttpServletRequestBuilder autenticada(MockHttpServletRequestBuilder request) {
        return request.header("Authorization", AUTH).contentType(MediaType.APPLICATION_JSON);
    }

    private static long idDe(String json, String campo) {
        Matcher matcher = Pattern.compile("\"" + campo + "\"\\s*:\\s*(\\d+)").matcher(json);
        if (!matcher.find()) {
            throw new AssertionError("No se encontró " + campo + " en: " + json);
        }
        return Long.parseLong(matcher.group(1));
    }

    @Test
    @Order(1)
    void conBaseDeDatosReal_sinToken_debeResponder403() throws Exception {
        mockMvc.perform(get("/api/regiones")).andExpect(status().isForbidden());
    }

    @Test
    @Order(2)
    void creaRegionYComunaEnLaBaseDeDatos() throws Exception {
        String region = mockMvc.perform(autenticada(post("/api/regiones")).content("{\"nombreRegion\":\"Region IT\"}"))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        idRegion = idDe(region, "idRegion");

        String comuna = mockMvc.perform(autenticada(post("/api/comunas"))
                        .content("{\"nombreComuna\":\"Comuna IT\",\"idRegion\":" + idRegion + "}"))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        idComuna = idDe(comuna, "idComuna");
    }

    @Test
    @Order(3)
    void creaCoordenadaYLaConsultaComoGeoJson() throws Exception {
        String coordenada = mockMvc.perform(autenticada(post("/api/coordenadas")).content(
                        "{\"ubicacionLat\":-33.045,\"ubicacionLon\":-71.61,\"idReporte\":9001,\"idComuna\":" + idComuna
                                + ",\"direccion\":\"Prueba de integracion 123\"}"))
                .andExpect(status().isCreated())
                .andReturn().getResponse().getContentAsString();
        idCoordenada = idDe(coordenada, "idUbicacionCoordenadas");

        mockMvc.perform(autenticada(get("/api/geo/coordenadas/comuna/" + idComuna)))
                .andExpect(status().isOk())
                .andExpect(content().string(containsString("FeatureCollection")));
        mockMvc.perform(autenticada(get("/api/coordenadas/" + idCoordenada)))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.direccion").value("Prueba de integracion 123"));
    }

    @Test
    @Order(4)
    void rechazaUnaCoordenadaConUnaComunaInexistente() throws Exception {
        mockMvc.perform(autenticada(post("/api/coordenadas")).content(
                        "{\"ubicacionLat\":-33.0,\"ubicacionLon\":-71.0,\"idReporte\":9002,\"idComuna\":999999,\"direccion\":\"x\"}"))
                .andExpect(status().isNotFound());
    }

    @Test
    @Order(5)
    void eliminaLaCoordenadaYDejaDeExistir() throws Exception {
        mockMvc.perform(autenticada(delete("/api/coordenadas/" + idCoordenada))).andExpect(status().isNoContent());
        mockMvc.perform(autenticada(get("/api/coordenadas/" + idCoordenada))).andExpect(status().isNotFound());
    }
}
