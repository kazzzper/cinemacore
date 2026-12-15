package com.cinemacore.app.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.Circle
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.cinemacore.app.domain.SourceMode
import com.cinemacore.app.ui.CinemacoreViewModel
import com.cinemacore.app.ui.theme.CinemaColors
import com.cinemacore.app.ui.theme.CinemaSpacing
import kotlinx.coroutines.launch

/** Dedicated management page for catalog source selection and server endpoints. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ServerHubScreen(
    app: CinemacoreViewModel,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scope = rememberCoroutineScope()
    var switchingSource by remember { mutableStateOf(false) }
    var gatewayDraft by rememberSaveable { mutableStateOf(app.settings.gatewayUrl) }
    var tmdbDraft by rememberSaveable { mutableStateOf(app.settings.tmdbKey) }

    Scaffold(
        modifier = modifier.fillMaxSize(),
        containerColor = CinemaColors.Background,
        topBar = {
            TopAppBar(
                title = { Text("Source & Server Hub") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = CinemaColors.Background,
                    titleContentColor = CinemaColors.TextPrimary,
                    navigationIconContentColor = CinemaColors.TextPrimary,
                ),
            )
        },
    ) { innerPadding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = CinemaSpacing.screenHorizontal, vertical = CinemaSpacing.x4),
            verticalArrangement = Arrangement.spacedBy(CinemaSpacing.x4),
        ) {
            StatusCard(
                isLive = app.isLive,
                switching = switchingSource,
                note = app.sourceNote,
            )

            HubSectionHeader("CATALOG SOURCE")

            SourceOptionCard(
                title = "Built-in Direct",
                subtitle = "Connects directly to MovieBox gateways with local signing.",
                selected = app.settings.sourceMode == SourceMode.BUILT_IN,
                onClick = {
                    switchingSource = true
                    scope.launch {
                        try {
                            app.setSourceMode(SourceMode.BUILT_IN)
                        } finally {
                            switchingSource = false
                        }
                    }
                },
            )

            SourceOptionCard(
                title = "StreamHype Web",
                subtitle = "Catalog from TMDB; playback opens the in-app web player.",
                selected = app.settings.sourceMode == SourceMode.STREAM_HYPE,
                onClick = {
                    switchingSource = true
                    scope.launch {
                        try {
                            app.setSourceMode(SourceMode.STREAM_HYPE)
                        } finally {
                            switchingSource = false
                        }
                    }
                },
            )

            SourceOptionCard(
                title = "Gateway Server",
                subtitle = "Routes catalog and streams through your own Go gateway.",
                selected = app.settings.sourceMode == SourceMode.GATEWAY,
                onClick = {
                    switchingSource = true
                    scope.launch {
                        try {
                            app.setSourceMode(SourceMode.GATEWAY)
                        } finally {
                            switchingSource = false
                        }
                    }
                },
            )

            if (app.settings.sourceMode == SourceMode.GATEWAY) {
                HubSectionHeader("GATEWAY ENDPOINT")
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(CinemaColors.Surface)
                        .border(0.75.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(14.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    OutlinedTextField(
                        value = gatewayDraft,
                        onValueChange = { gatewayDraft = it },
                        label = { Text("Gateway URL") },
                        singleLine = true,
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Button(
                        onClick = { scope.launch { app.setGatewayUrl(gatewayDraft) } },
                        enabled = gatewayDraft != app.settings.gatewayUrl,
                        colors = ButtonDefaults.buttonColors(containerColor = CinemaColors.Brand),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp),
                    ) {
                        Text("Apply & Reconnect")
                    }
                }
            }

            if (app.settings.sourceMode == SourceMode.STREAM_HYPE) {
                HubSectionHeader("TMDB API KEY")
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(CinemaColors.Surface)
                        .border(0.75.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(14.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    OutlinedTextField(
                        value = tmdbDraft,
                        onValueChange = { tmdbDraft = it },
                        label = { Text("Custom TMDB Key (optional)") },
                        singleLine = true,
                        modifier = Modifier.fillMaxWidth(),
                    )
                    Button(
                        onClick = { scope.launch { app.setTmdbKey(tmdbDraft) } },
                        enabled = tmdbDraft != app.settings.tmdbKey,
                        colors = ButtonDefaults.buttonColors(containerColor = CinemaColors.Brand),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp),
                    ) {
                        Text("Save Key")
                    }
                }
            }
        }
    }
}

@Composable
private fun StatusCard(
    isLive: Boolean,
    switching: Boolean,
    note: String,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(CinemaColors.Surface)
            .border(0.75.dp, Color.White.copy(alpha = 0.1f), RoundedCornerShape(14.dp))
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(10.dp)
                .clip(CircleShape)
                .background(if (isLive) CinemaColors.Accent else CinemaColors.Brand),
        )
        Spacer(Modifier.width(12.dp))
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = when {
                    switching -> "Switching source…"
                    isLive -> "Connected"
                    else -> "Degraded / Offline"
                },
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
            )
            Text(
                text = note,
                style = MaterialTheme.typography.bodySmall,
                color = CinemaColors.TextSecondary,
            )
        }
        if (switching) {
            CircularProgressIndicator(
                modifier = Modifier.size(18.dp),
                strokeWidth = 2.dp,
                color = CinemaColors.Brand,
            )
        }
    }
}

@Composable
private fun SourceOptionCard(
    title: String,
    subtitle: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 68.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(if (selected) CinemaColors.SurfaceElevated else CinemaColors.Surface)
            .border(
                width = if (selected) 1.5.dp else 0.75.dp,
                color = if (selected) CinemaColors.Brand else Color.White.copy(alpha = 0.08f),
                shape = RoundedCornerShape(14.dp),
            )
            .clickable(onClick = onClick)
            .padding(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = MaterialTheme.typography.titleSmall,
                color = CinemaColors.TextPrimary,
            )
            Spacer(Modifier.height(2.dp))
            Text(
                text = subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = CinemaColors.TextSecondary,
            )
        }
        Spacer(Modifier.width(12.dp))
        Icon(
            imageVector = if (selected) Icons.Filled.CheckCircle else Icons.Outlined.Circle,
            contentDescription = null,
            tint = if (selected) CinemaColors.Brand else CinemaColors.Separator,
        )
    }
}

@Composable
private fun HubSectionHeader(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelSmall.copy(
            fontWeight = FontWeight.Bold,
            letterSpacing = 1.1.sp,
        ),
        color = CinemaColors.TextSecondary,
    )
}
