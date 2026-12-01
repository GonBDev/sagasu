
const captureButton = document.getElementById("capture");
const statusText = document.getElementById("status");
const preview = document.getElementById("preview");
const downloadLink = document.getElementById("download");

const SAGASU_URL = "http://localhost:3000/captured_orders";

// Local development only.
// Use the same value configured in Rails.
const EXTENSION_TOKEN = "98a8e59b0d78b7f8965a858a29ae728f2ed4a3a88d5286912d6bf41eb6d77803";

captureButton.addEventListener("click", async () => {
  captureButton.disabled = true;
  preview.hidden = true;
  downloadLink.hidden = true;

  try {
    statusText.textContent = "Capturing page...";

    const [tab] = await chrome.tabs.query({
      active: true,
      currentWindow: true
    });

    if (!tab || !tab.windowId || !tab.url) {
      throw new Error("Could not find the active tab.");
    }

    const dataUrl = await new Promise((resolve, reject) => {
      chrome.tabs.captureVisibleTab(
        tab.windowId,
        { format: "png" },
        (result) => {
          if (chrome.runtime.lastError || !result) {
            reject(new Error(
              chrome.runtime.lastError?.message ||
              "Screenshot failed."
            ));
          } else {
            resolve(result);
          }
        }
      );
    });

    const imageBlob = await (await fetch(dataUrl)).blob();

    const formData = new FormData();

    formData.append(
      "screenshot",
      imageBlob,
      "order-screenshot.png"
    );

    formData.append("source_url", tab.url);
    formData.append("page_title", tab.title || "");

    statusText.textContent = "Uploading to Sagasu...";

    const response = await fetch(SAGASU_URL, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${EXTENSION_TOKEN}`
      },
      body: formData
    });

    const result = await response.json().catch(() => ({}));

    if (!response.ok) {
      throw new Error(
        result.error ||
        result.errors?.join(", ") ||
        `Server error: ${response.status}`
      );
    }

    preview.src = dataUrl;
    preview.hidden = false;

    downloadLink.href = dataUrl;
    downloadLink.download = "order-screenshot.png";
    downloadLink.hidden = false;

    statusText.textContent =
      `Successfully saved! Capture #${result.id}`;

  } catch (error) {
    console.error("Sagasu error:", error);
    statusText.textContent = `Error: ${error.message}`;

  } finally {
    captureButton.disabled = false;
  }
});
