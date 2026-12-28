package example.relay;

import java.net.http.HttpClient;
import java.time.Duration;
import java.util.Map;

import jakarta.servlet.http.HttpServletResponse;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.http.ResponseEntity;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;
import org.springframework.web.client.RestClientResponseException;

@SpringBootApplication
public class RelayWeb {
    public static void main(String[] args) {
        SpringApplication.run(RelayWeb.class, args);
    }
}

@Controller
class DeskController {
    public record Order(int id, String title, String location, String priority, String status, int version) {}

    private final RestClient api;

    DeskController(@Value("${APP_URL}") String url) {
        var http = HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(1))
            .version(HttpClient.Version.HTTP_1_1).build();
        var requests = new JdkClientHttpRequestFactory(http);
        requests.setReadTimeout(Duration.ofSeconds(4));
        api = RestClient.builder().requestFactory(requests).baseUrl(url).build();
    }

    @ExceptionHandler(RestClientException.class)
    ResponseEntity<String> unavailable(RestClientException error) {
        System.getLogger("relay").log(System.Logger.Level.WARNING,
            "Application request failed ({0})", error.getClass().getSimpleName());
        return ResponseEntity.status(503).body("Work orders are unavailable. Please retry shortly.");
    }

    @GetMapping("/live")
    @ResponseBody
    String live() {
        return "ok";
    }

    @GetMapping("/ready")
    ResponseEntity<Void> ready() {
        var result = api.get().uri("/ready").retrieve().toBodilessEntity();
        return ResponseEntity.status(result.getStatusCode().is2xxSuccessful() ? 200 : 503).build();
    }

    @GetMapping("/")
    String index(Model model, HttpServletResponse response) {
        response.setHeader("Cache-Control", "no-store");
        model.addAttribute("orders", api.get().uri("/orders").retrieve().body(Order[].class));
        return "index";
    }

    @PostMapping(path = "/orders", consumes = "application/json")
    ResponseEntity<Void> create(@RequestBody Map<String, Object> body) {
        return submit("/orders", body);
    }

    @PostMapping(path = "/orders/{id}/advance", consumes = "application/json")
    ResponseEntity<Void> advance(@PathVariable int id, @RequestBody Map<String, Object> body) {
        return submit("/orders/" + id + "/advance", body);
    }

    private ResponseEntity<Void> submit(String path, Map<String, Object> body) {
        int status;
        try {
            status = api.post().uri(path).body(body).retrieve().toBodilessEntity().getStatusCode().value();
        } catch (RestClientResponseException error) {
            status = error.getStatusCode().value();
        }
        return switch (status) {
            case 200, 201, 400, 404, 409 -> ResponseEntity.status(status).build();
            default -> ResponseEntity.status(503).build();
        };
    }
}
