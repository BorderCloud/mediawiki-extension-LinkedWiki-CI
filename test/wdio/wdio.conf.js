'use strict';
const path = require('path');
// require( 'dotenv' ).config();
// const { config } = require( '../../servers/mediawiki1/htdocs/w/tests/selenium/wdio-mediawiki/wdio-defaults.conf.js' );

exports.config = {
	logLevel: 'error', 
	bail: 0,

	// Timeouts WebDriverIO / HTTP (évite de couper avant Mocha ou de masquer les lenteurs)
	// waitforTimeout: 45000,
	// connectionRetryTimeout: 120000,
	// connectionRetryCount: 3,


	reporters: ['spec'],
	maxInstances: 1,
	capabilities: [
		{
		maxInstances: 1,
		browserName:   process.env._BROWSER || 'chrome', //firefox
		acceptInsecureCerts: true,
		excludeDriverLogs: ['*'],
		// 'goog:chromeOptions': {
		//   args: ['--window-size=1920,1080'],
		// },

		'wdio:chromedriverOptions': {
			binary: '/usr/bin/chromedriver',
			logLevel: 'INFO'
		}
		},
	],
	
	mochaOpts: {
		timeout: 900000 // en millisecondes, pas en secondes
	},

	params: {
		urlWiki1: 'http://serverdev-mediawiki1.localdomain/',
		urlWiki2: 'http://serverdev-mediawiki2.localdomain/',
		usernameAdmin: 'Admin', 
		usernameClassic: 'userClassic', 
		usernameData: 'userData',
		password: 'dockerpass'
	},

	// before: function (capabilities, specs) {
    //     console.log('--- Configuration Parameters ---');
    //     console.log(`urlWiki1: ${this.params.urlWiki1}`);
    //     console.log(`urlWiki2: ${this.params.urlWiki2}`);
    //     console.log(`usernameAdmin: ${this.params.usernameAdmin}`);
    //     console.log(`password: ${this.params.password}`);
    //     console.log('------------------------------');
    // },

	// onPrepare: function (config, capabilities) {
	// 	console.log('--------------------------------------------------');
	// 	console.log('Configuration WebdriverIO :');
    // 	console.log(JSON.stringify(config, null, 2));
	// 	console.log('--------------------------------------------------');
	// }

	// afterTest: async function (test, context, { error, passed }) {
	// 	if (passed) return;

	// 	const fs = require('fs');
	// 	const path = require('path');
	// 	const dir = path.resolve(__dirname, '../../coverage/debug-wdio');
	// 	fs.mkdirSync(dir, { recursive: true });

	// 	const safeName = `${Date.now()}_${test.title.replace(/[^a-z0-9_-]/gi, '_')}`;
	// 	let currentUrl = 'unknown';
	// 	try {
	// 		currentUrl = await browser.getUrl();
	// 	} catch (_) {}

	// 	console.error(`[WDIO FAIL] "${test.title}" | URL=${currentUrl} | err=${error && error.message}`);

	// 	try {
	// 		await browser.saveScreenshot(path.join(dir, `${safeName}.png`));
	// 	} catch (e) {
	// 		console.error(`[WDIO DEBUG] screenshot KO: ${e.message}`);
	// 	}

	// 	try {
	// 		const html = await browser.getPageSource();
	// 		fs.writeFileSync(path.join(dir, `${safeName}.html`), html, 'utf8');
	// 	} catch (e) {
	// 		console.error(`[WDIO DEBUG] html KO: ${e.message}`);
	// 	}
	// },
};
