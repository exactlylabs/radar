import { Controller } from "@hotwired/stimulus"
import handleError from "./error_handler_controller";

const REFRESH_INTERVAL_MS = 10000;

export default class extends Controller {
  static values = {
    url: String
  }

  connect() {
    this.intervalId = setInterval(() => this.refresh(), REFRESH_INTERVAL_MS);
  }

  disconnect() {
    clearInterval(this.intervalId);
  }

  refresh() {
    fetch(this.urlValue, { headers: { Accept: "text/vnd.turbo-stream.html" } })
      .then(response => {
        if(!response.ok) throw new Error(`Public pod status refresh failed with ${response.status}`);
        return response.text();
      })
      .then(html => Turbo.renderStreamMessage(html))
      .catch(error => handleError(error, this.identifier, false));
  }
}
